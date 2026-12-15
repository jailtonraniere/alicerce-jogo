import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import type { RankingEntry } from "./types";
import { EVENTO } from "./config";

// Ranking do evento no Supabase. Sem as variaveis VITE_SUPABASE_URL e
// VITE_SUPABASE_ANON_KEY, o jogo funciona com ranking local (no aparelho).
// So a anon key vai no front; a seguranca esta na RLS.
//
// Envio de pontuacoes:
// - cada pontuacao ganha um identificador (id) no aparelho e entra numa fila
//   guardada no aparelho ANTES do envio: fechar a aba no meio nao perde nada;
// - a fila e enviada um lote por vez; se a resposta se perder e o jogo reenviar,
//   o banco responde "ja existe" (409) para aquele id e nada se repete;
// - se um lote for recusado, as linhas vao uma por uma, para uma invalida nao
//   derrubar as validas;
// - reenvio ao abrir o jogo, quando a rede volta e a cada 30 s enquanto houver fila;
// - se o banco estiver recebendo envios demais (429), a pontuacao espera na fila.

const url = import.meta.env.VITE_SUPABASE_URL;
const anon = import.meta.env.VITE_SUPABASE_ANON_KEY;

const PRAZO_MS = 8000; // tempo maximo de cada chamada ao Supabase
const REENVIO_MS = 30000;
const LOTE = 50;
const MAX_LISTA = 1000;

// Na rede de um evento a conexao pode ficar pendurada por minutos sem falhar.
function fetchComPrazo(input: RequestInfo | URL, init: RequestInit = {}): Promise<Response> {
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), PRAZO_MS);
  const externo = init.signal;
  if (externo) {
    if (externo.aborted) ctrl.abort();
    else externo.addEventListener("abort", () => ctrl.abort(), { once: true });
  }
  return fetch(input, { ...init, signal: ctrl.signal }).finally(() => clearTimeout(timer));
}

const client: SupabaseClient | null =
  url && anon
    ? createClient(url, anon, {
        auth: { persistSession: false, autoRefreshToken: false },
        global: { fetch: fetchComPrazo },
      })
    : null;

export const online = !!client;

const LS_LOCAL = "alicerce_run_ranking"; // ranking local (sem Supabase)
const LS_PENDING = "alicerce_run_pendentes"; // fila de envio

// salvo: gravado no Supabase | local: modo sem Supabase | pendente: guardado
// no aparelho, sera reenviado | recusado: o banco nao aceitou (dados invalidos)
// | nome: o banco nao aceitou o nome (formato ou termo bloqueado); pode tentar outro
export type SaveResult = "salvo" | "local" | "pendente" | "recusado" | "nome";

type Pendente = RankingEntry & { id: string };

// ---- armazenamento (se o aparelho recusar, segura na memoria desta aba) ----
const memoria = new Map<string, string>();

function readList<T>(key: string): T[] {
  try {
    const raw = memoria.get(key) ?? localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T[]) : [];
  } catch {
    return [];
  }
}

function writeList<T>(key: string, list: T[]) {
  const raw = JSON.stringify(list.slice(-MAX_LISTA));
  try {
    localStorage.setItem(key, raw);
    memoria.delete(key);
  } catch {
    memoria.set(key, raw);
  }
}

function novoId(): string {
  if (typeof crypto.randomUUID === "function") return crypto.randomUUID();
  // fora de https (ex.: teste pela rede local) randomUUID nao existe
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

// Fila de envio. Entradas antigas (versao anterior do jogo) ganham id aqui.
function lerFila(): Pendente[] {
  const fila = readList<RankingEntry & { id?: string }>(LS_PENDING);
  let mudou = false;
  const comId = fila.map((e) => {
    if (e.id) return e as Pendente;
    mudou = true;
    return { ...e, id: novoId() };
  });
  if (mudou) writeList(LS_PENDING, comId);
  return comId;
}

// ---- envio ----
// Recusa definitiva: dados invalidos (regras do banco). Qualquer outra falha
// (sem rede, prazo esgotado, servidor fora, projeto pausado) fica na fila.
const RECUSA = new Set([400, 409, 413, 422]);
let enviarId = true; // desligado se o banco ainda nao permitir gravar o id
type Resposta = "ok" | "recusado" | "nome";
const resultados = new Map<string, Resposta>();
let fluxo: Promise<void> = Promise.resolve();

function linha(e: Pendente) {
  return {
    ...(enviarId ? { id: e.id } : {}),
    nome: e.nome,
    pontos: e.pontos,
    municipios: e.municipios,
    personagem: e.personagem,
    evento: e.evento,
    duracao_ms: e.duracao_ms,
  };
}

async function enviar(lote: Pendente[]): Promise<Resposta | "rede"> {
  if (!client) return "rede";
  try {
    const { error, status } = await client.from("ranking").insert(lote.map(linha));
    if (!error) return "ok";
    if (enviarId && error.code === "42501") {
      // migracao do id ainda nao aplicada: envia como antes (sem protecao contra repeticao)
      console.warn("Ranking: banco sem permissao para o id, enviando sem ele.");
      enviarId = false;
      return enviar(lote);
    }
    if (status === 409 && enviarId && lote.length === 1) return "ok"; // ja estava salvo
    console.warn("Ranking: envio nao aceito.", status, error.code, error.message);
    if (!RECUSA.has(status)) return "rede";
    // regras do nome no banco: ranking_nome_formato, ranking_nome_bloqueado
    return /ranking_nome_/.test(error.message ?? "") ? "nome" : "recusado";
  } catch {
    return "rede";
  }
}

function concluir(lote: Pendente[], r: Resposta) {
  const ids = new Set(lote.map((e) => e.id));
  ids.forEach((id) => resultados.set(id, r));
  writeList(LS_PENDING, lerFila().filter((e) => !ids.has(e.id)));
}

async function passada() {
  const fila = lerFila();
  for (let i = 0; i < fila.length; i += LOTE) {
    const lote = fila.slice(i, i + LOTE);
    const r = await enviar(lote);
    if (r === "rede") return; // o resto espera a proxima tentativa
    if (r === "ok" || lote.length === 1) {
      concluir(lote, r);
      continue;
    }
    for (const e of lote) {
      const r1 = await enviar([e]);
      if (r1 === "rede") return;
      concluir([e], r1);
    }
  }
}

// Um envio por vez: quem chama durante um envio espera e faz outra passada.
export function flushPending(): Promise<void> {
  if (!client) return Promise.resolve();
  fluxo = fluxo.catch(() => undefined).then(passada);
  return fluxo;
}

export function iniciarReenvio() {
  if (!client) return;
  void flushPending();
  window.addEventListener("online", () => void flushPending());
  window.setInterval(() => {
    if (document.visibilityState === "visible" && lerFila().length) void flushPending();
  }, REENVIO_MS);
}

// Um resultado para cada pontuacao, na mesma ordem.
export async function saveScores(entries: RankingEntry[]): Promise<SaveResult[]> {
  if (!client) {
    writeList(LS_LOCAL, [...readList<RankingEntry>(LS_LOCAL), ...entries]);
    return entries.map(() => "local");
  }
  const novos: Pendente[] = entries.map((e) => ({ ...e, id: novoId() }));
  writeList(LS_PENDING, [...lerFila(), ...novos]);
  await flushPending();
  return novos.map((e) => {
    const r = resultados.get(e.id);
    resultados.delete(e.id);
    return r === "ok" ? "salvo" : r ?? "pendente";
  });
}

// null: nao foi possivel ler o ranking agora (sem rede, prazo, servidor fora).
export async function getTopRanking(limit = 8): Promise<RankingEntry[] | null> {
  if (!client) {
    return readList<RankingEntry>(LS_LOCAL)
      .filter((e) => e.evento === EVENTO)
      .sort((a, b) => b.pontos - a.pontos)
      .slice(0, limit);
  }
  const { data, error } = await client
    .from("v_ranking_top")
    .select("nome, personagem, pontos, municipios, evento, created_at")
    .eq("evento", EVENTO)
    .order("pontos", { ascending: false })
    .limit(limit);
  if (error || !data) return null;
  return data as RankingEntry[];
}

// Posicao de uma pontuacao no ranking do evento (1 = primeiro lugar).
export async function rankOf(pontos: number): Promise<number | null> {
  if (!client) {
    return readList<RankingEntry>(LS_LOCAL).filter((e) => e.evento === EVENTO && e.pontos > pontos).length + 1;
  }
  const { count, error } = await client
    .from("v_ranking_top")
    .select("pontos", { count: "exact", head: true })
    .eq("evento", EVENTO)
    .gt("pontos", pontos);
  return error || count === null ? null : count + 1;
}
