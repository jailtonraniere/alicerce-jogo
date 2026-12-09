-- Alicerce Run: envio unico de cada pontuacao.
--
-- O jogo passa a gerar no aparelho o id (uuid) de cada pontuacao. Se a resposta
-- do banco se perder na rede do evento e o jogo reenviar, o mesmo id volta como
-- "ja existe" (409) e nenhuma linha se repete.
--
-- Rode este arquivo inteiro no SQL Editor do Supabase. Pode rodar mais de uma vez.
-- Antes dele, o jogo continua funcionando: envia sem o id, como fazia antes.

grant insert (id) on public.ranking to anon;

-- Conferir (deve listar id junto com as outras colunas):
-- select column_name, privilege_type from information_schema.column_privileges
--  where table_name = 'ranking' and grantee = 'anon' order by 2, 1;
