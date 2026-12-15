-- Alicerce Run: seguranca do ranking.
-- Rode este arquivo inteiro no SQL Editor do Supabase, depois de
-- 20261126000001_ranking_so_nome.sql e 20261209000001_ranking_envio_unico.sql.
-- Pode rodar mais de uma vez. Se rodar de novo a 20261126000001, rode as
-- outras duas em seguida (ela refaz permissoes e regras).
--
-- 1. Nomes: de 1 a 30 caracteres, sem espaco nas pontas, sem caracteres de
--    controle, sem os que invertem a ordem do texto e sem nome so de
--    caracteres invisiveis.
-- 2. Termos ofensivos: lista editavel (tabela ranking_bloqueio). O jogo avisa
--    o visitante para escolher outro nome.
-- 3. Moderacao: ocultar uma linha do ranking sem apagar (coluna visivel).
-- 4. Freio contra envio em massa: no maximo 120 pontuacoes por minuto vindas do
--    mesmo endereco de internet e 600 por minuto no total. Acima disso o banco
--    responde "muitos envios" (HTTP 429) e o jogo guarda a pontuacao e tenta de
--    novo depois, sem perder nada. O endereco nao e guardado: so um resumo
--    (hash) dele, apagado na primeira gravacao depois de 10 minutos.
-- 5. Fecha a gravacao anonima na tabela antiga de leads, se ela existir.

-- =========================================================
-- 1. Formato do nome (NOT VALID: vale para gravacoes novas)
-- =========================================================
alter table public.ranking drop constraint if exists ranking_nome_len;
alter table public.ranking drop constraint if exists ranking_nome_formato;
alter table public.ranking add constraint ranking_nome_formato check (
  char_length(nome) between 1 and 30
  -- sem espaco de nenhum tipo no comeco ou no fim
  and nome !~ E'^[\\s   -     　]'
  and nome !~ E'[\\s   -     　]$'
  -- sem caracteres de controle nem os que invertem a ordem do texto
  and nome !~ E'[\u0001-\u001F\u007F-\u009F؜‎‏‪-‮⁦-⁩]'
  -- pelo menos um caractere visivel
  and nome ~ E'[^\\s ­͏ᅟᅠ ឴឵᠋-᠎ -‏ -  -⁯　ㅤ︀-️﻿ﾠ]'
) not valid;

-- =========================================================
-- 2. Termos ofensivos
-- =========================================================
create table if not exists public.ranking_bloqueio (
  termo text primary key,
  palavra_inteira boolean not null default false -- true: so bloqueia a palavra isolada
);
alter table public.ranking_bloqueio enable row level security;
revoke all on public.ranking_bloqueio from anon, authenticated;

-- minusculas, sem acento, numeros e simbolos lidos como letras (p0rr4 -> porra)
-- e letras repetidas reduzidas a uma (poooorra -> pora)
create or replace function public.ranking_normalizar(t text) returns text
language sql immutable set search_path = pg_catalog, pg_temp as $$
  select regexp_replace(
    translate(lower(t),
      'áàâãäåéèêëíìîïóòôõöúùûüçñýÿ0134578@$!|',
      'aaaaaaeeeeiiiiooooouuuucnyyoieastbasil'),
    '([a-z])\1+', '\1', 'g')
$$;

-- Compara palavra por palavra. Letras soltas em sequencia ("p o r r a",
-- "b.o.s.t.a") viram uma palavra so; palavras normais nao se juntam, para
-- "Robo Stanley" nao virar "robostanley".
create or replace function public.ranking_nome_ofensivo(p_nome text) returns boolean
language sql stable set search_path = public, pg_temp as $$
  with n as (
    select regexp_split_to_array(
      public.ranking_normalizar(regexp_replace(public.ranking_normalizar(p_nome),
        '(\m[a-z])[^a-z]+(?=[a-z]\M)', '\1', 'g')),
      '[^a-z]+') as palavras
  )
  select exists (
    select 1 from public.ranking_bloqueio b, n, unnest(n.palavras) as w(palavra)
    where case
      when b.palavra_inteira then w.palavra = public.ranking_normalizar(b.termo)
      else position(public.ranking_normalizar(b.termo) in w.palavra) > 0
    end
  )
$$;

revoke execute on function public.ranking_normalizar(text) from public, anon, authenticated;
revoke execute on function public.ranking_nome_ofensivo(text) from public, anon, authenticated;

-- lista inicial: trechos que bloqueiam em qualquer parte do nome...
insert into public.ranking_bloqueio (termo, palavra_inteira) values
  ('caralho', false), ('porra', false), ('buceta', false), ('boceta', false),
  ('piroca', false), ('arromba', false), ('otario', false), ('babaca', false),
  ('vagabund', false), ('vadia', false), ('prostitut', false), ('estupr', false),
  ('viadinho', false), ('sapatao', false), ('traveco', false), ('retardad', false),
  ('nazis', false), ('hitler', false), ('putaria', false), ('punheta', false),
  ('siririca', false), ('xoxota', false), ('xereca', false), ('filhodaputa', false),
  ('fodase', false), ('foder', false), ('fudid', false), ('fodid', false),
  ('merda', false), ('bosta', false), ('cuzao', false), ('cusao', false),
  ('cuzinho', false), ('crioulo', false), ('porno', false), ('fuck', false),
  ('shit', false), ('bitch', false), ('nigg', false)
on conflict (termo) do nothing;

-- ...e palavras que so bloqueiam isoladas (para nao barrar nomes como Disputa ou Computador)
insert into public.ranking_bloqueio (termo, palavra_inteira) values
  ('cu', true), ('rola', true), ('puta', true), ('puto', true), ('putas', true),
  ('putos', true), ('foda', true), ('fdp', true), ('vsf', true), ('vtnc', true),
  ('tnc', true), ('pqp', true), ('krl', true), ('crl', true), ('corno', true),
  ('viado', true), ('bicha', true), ('macaco', true), ('penis', true),
  ('vagina', true), ('sexo', true), ('dick', true), ('cunt', true)
on conflict (termo) do nothing;

-- =========================================================
-- 3. Moderacao: linha oculta some do ranking (tabela e view) sem ser apagada
-- =========================================================
alter table public.ranking add column if not exists visivel boolean not null default true;

drop policy if exists ranking_select_publico on public.ranking;
create policy ranking_select_publico
  on public.ranking for select
  to anon, authenticated
  using (visivel);

-- =========================================================
-- 4. Freio contra envio em massa
-- =========================================================
create table if not exists public.ranking_config (
  chave text primary key,
  valor text not null
);
alter table public.ranking_config enable row level security;
revoke all on public.ranking_config from anon, authenticated;
insert into public.ranking_config (chave, valor)
  values ('sal', gen_random_uuid()::text)
  on conflict (chave) do nothing;

create table if not exists public.ranking_envios (
  origem text not null, -- hash do endereco de internet, nunca o endereco
  em timestamptz not null default now()
);
create index if not exists ranking_envios_origem_em_idx on public.ranking_envios (origem, em);
create index if not exists ranking_envios_em_idx on public.ranking_envios (em);
alter table public.ranking_envios enable row level security;
revoke all on public.ranking_envios from anon, authenticated;

-- Roda antes de cada gravacao. Erros:
--   23514 (HTTP 400) "ranking_nome_bloqueado": o jogo pede outro nome
--   PT429 (HTTP 429) "ranking_limite": o jogo guarda e tenta de novo depois
-- O endereco vem do cabecalho da Cloudflare (cf-connecting-ip), que o
-- visitante nao consegue trocar; x-forwarded-for fica so como reserva, por
-- isso existe tambem o teto total, que nao depende do endereco.
create or replace function public.ranking_antes_de_gravar() returns trigger
language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_headers json := nullif(current_setting('request.headers', true), '')::json;
  v_ip text;
  v_origem text := '-';
begin
  if public.ranking_nome_ofensivo(new.nome) then
    raise exception using errcode = '23514', message = 'ranking_nome_bloqueado: nome nao permitido no ranking';
  end if;

  delete from public.ranking_envios where em < now() - interval '10 minutes';

  v_ip := nullif(btrim(coalesce(
    v_headers ->> 'cf-connecting-ip',
    split_part(v_headers ->> 'x-forwarded-for', ',', 1))), '');
  if v_ip is not null then
    v_origem := encode(sha256(convert_to(
      v_ip || (select valor from public.ranking_config where chave = 'sal'), 'UTF8')), 'hex');
    if (select count(*) from public.ranking_envios
        where origem = v_origem and em > now() - interval '1 minute') >= 120 then
      raise exception using errcode = 'PT429', message = 'ranking_limite: muitos envios deste endereco';
    end if;
  end if;

  if (select count(*) from public.ranking_envios where em > now() - interval '1 minute') >= 600 then
    raise exception using errcode = 'PT429', message = 'ranking_limite: muitos envios no total';
  end if;

  insert into public.ranking_envios (origem) values (v_origem);
  return new;
end $$;

revoke execute on function public.ranking_antes_de_gravar() from public, anon, authenticated;

drop trigger if exists ranking_antes_de_gravar on public.ranking;
create trigger ranking_antes_de_gravar
  before insert on public.ranking
  for each row execute function public.ranking_antes_de_gravar();

-- =========================================================
-- 5. Permissoes
-- =========================================================
do $$
begin
  if to_regclass('public.lead') is not null then
    execute 'revoke all on public.lead from anon, authenticated';
    execute 'drop policy if exists lead_insert_anon on public.lead';
  end if;
end $$;

revoke all on public.v_ranking_top from anon, authenticated;
grant select on public.v_ranking_top to anon, authenticated;

-- =========================================================
-- Moderacao (copie para o SQL Editor; troque 'nome-do-evento')
-- =========================================================
-- Ver o topo do evento, com pontos por segundo para achar pontuacao estranha:
--   select id, nome, pontos, duracao_ms,
--          round(pontos * 1000.0 / greatest(duracao_ms, 1)) as pontos_por_segundo,
--          visivel, created_at
--     from public.ranking where evento = 'nome-do-evento'
--    order by pontos desc limit 30;
-- Ocultar uma linha:      update public.ranking set visivel = false where id = '...';
-- Mostrar de novo:        update public.ranking set visivel = true where id = '...';
-- Bloquear um termo:      insert into public.ranking_bloqueio (termo, palavra_inteira)
--                           values ('termo', false) on conflict do nothing;
-- Ocultar nomes ja gravados que tenham termos bloqueados:
--   update public.ranking set visivel = false where public.ranking_nome_ofensivo(nome);
