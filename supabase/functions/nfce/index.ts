// Spendle: abre a página da nota fiscal (NFC-e) para a versão web do app.
//
// O navegador não deixa o site do Spendle ler páginas da Sefaz (CORS), então
// a web pede para esta função buscar a página. Para ninguém usar a função
// como um "proxy" aberto:
// - só atende quem está logado no Spendle (confere o login aqui, não só a
//   chave pública do app);
// - só abre endereços .gov.br, inclusive quando a página redireciona;
// - cada pessoa abre no máximo 60 notas por hora (migração 0014);
// - corta pedidos grandes, páginas grandes e sites que demoram;
// - nunca devolve detalhes de erro internos.
//
// Não usa nenhum segredo: SUPABASE_URL e SUPABASE_ANON_KEY já existem em
// toda função do Supabase. Opcional: SPENDLE_ORIGINS com os endereços do app
// web separados por vírgula (ex.: https://seunome.github.io), para só esses
// sites poderem chamar a função pelo navegador.

const MAX_BODY_BYTES = 4 * 1024; // pedido: só um endereço
const MAX_URL_LENGTH = 2048;
const MAX_PAGE_BYTES = 2 * 1024 * 1024; // página da nota
const MAX_REDIRECTS = 5;
const TIMEOUT_MS = 15_000;
const LOCAL_LIMIT_PER_HOUR = 60;

const allowedOrigins = (Deno.env.get("SPENDLE_ORIGINS") ?? "")
  .split(",")
  .map((s) => s.trim())
  .filter((s) => s.length > 0);

function corsFor(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin") ?? "";
  const allow = allowedOrigins.length === 0
    ? "*"
    : (allowedOrigins.includes(origin) ? origin : allowedOrigins[0]);
  return {
    "Access-Control-Allow-Origin": allow,
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

/// Só sites da Sefaz: https ou http, sem usuário/senha, porta padrão,
/// terminando em .gov.br (e não um número de IP).
export function isAllowedTarget(u: URL): boolean {
  if (u.protocol !== "https:" && u.protocol !== "http:") return false;
  if (u.username !== "" || u.password !== "") return false;
  if (u.port !== "") return false;
  const host = u.hostname.toLowerCase().replace(/\.$/, "");
  if (!/^[a-z0-9.-]+$/.test(host)) return false;
  if (!host.endsWith(".gov.br")) return false;
  if (host.split(".").some((part) => part.length === 0)) return false;
  return true;
}

// Limite de reserva, por instância da função, se a migração 0014 ainda não
// foi rodada.
const localHits = new Map<string, number[]>();
function localAllow(userId: string): boolean {
  const now = Date.now();
  const recent = (localHits.get(userId) ?? []).filter((t) => now - t < 3_600_000);
  if (recent.length >= LOCAL_LIMIT_PER_HOUR) {
    localHits.set(userId, recent);
    return false;
  }
  recent.push(now);
  localHits.set(userId, recent);
  if (localHits.size > 10_000) localHits.clear();
  return true;
}

async function signedInUser(req: Request): Promise<string | null> {
  const auth = req.headers.get("Authorization") ?? "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (!auth.startsWith("Bearer ") || !supabaseUrl || !anonKey) return null;
  const res = await fetch(`${supabaseUrl}/auth/v1/user`, {
    headers: { Authorization: auth, apikey: anonKey },
    signal: AbortSignal.timeout(5_000),
  });
  if (!res.ok) return null;
  const user = await res.json().catch(() => null);
  return typeof user?.id === "string" ? user.id : null;
}

async function withinLimit(req: Request, userId: string): Promise<boolean> {
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  try {
    const res = await fetch(`${supabaseUrl}/rest/v1/rpc/nfce_allow`, {
      method: "POST",
      headers: {
        Authorization: req.headers.get("Authorization")!,
        apikey: anonKey,
        "Content-Type": "application/json",
      },
      body: "{}",
      signal: AbortSignal.timeout(5_000),
    });
    if (res.ok) return (await res.json()) === true;
    // Migração 0014 ainda não rodada: usa o limite desta instância.
    if (res.status === 404) return localAllow(userId);
    return false;
  } catch {
    return localAllow(userId);
  }
}

async function readLimited(body: ReadableStream<Uint8Array> | null, max: number): Promise<Uint8Array | null> {
  if (!body) return new Uint8Array();
  const reader = body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > max) {
      await reader.cancel().catch(() => {});
      return null;
    }
    chunks.push(value);
  }
  const out = new Uint8Array(total);
  let offset = 0;
  for (const c of chunks) {
    out.set(c, offset);
    offset += c.length;
  }
  return out;
}

/// Busca a página seguindo no máximo 5 redirecionamentos, todos .gov.br.
async function fetchReceipt(start: URL, signal: AbortSignal): Promise<Response | null> {
  let target = start;
  for (let i = 0; i <= MAX_REDIRECTS; i++) {
    const res = await fetch(target, {
      redirect: "manual",
      signal,
      headers: {
        "User-Agent":
          "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36",
        "Accept-Language": "pt-BR,pt;q=0.9",
      },
    });
    if (res.status < 300 || res.status >= 400) return res;
    const location = res.headers.get("Location");
    await res.body?.cancel().catch(() => {});
    if (!location) return null;
    const next = new URL(location, target);
    if (!isAllowedTarget(next)) return null;
    target = next;
  }
  return null;
}

export async function handle(req: Request): Promise<Response> {
  const cors = corsFor(req);
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...cors, "Content-Type": "application/json" },
    });
  if (req.method !== "POST") return json({ error: "Use POST." }, 405);

  try {
    const userId = await signedInUser(req);
    if (!userId) return json({ error: "Entre no Spendle para ler a nota." }, 401);

    const length = Number(req.headers.get("Content-Length") ?? "0");
    if (length > MAX_BODY_BYTES) return json({ error: "Pedido grande demais." }, 413);
    const raw = await readLimited(req.body, MAX_BODY_BYTES);
    if (raw === null) return json({ error: "Pedido grande demais." }, 413);

    let url: unknown;
    try {
      url = JSON.parse(new TextDecoder().decode(raw))?.url;
    } catch {
      return json({ error: "Pedido inválido." }, 400);
    }
    if (typeof url !== "string" || url.length > MAX_URL_LENGTH) {
      return json({ error: "Endereço não é de uma nota fiscal." }, 400);
    }
    let target: URL;
    try {
      target = new URL(url);
    } catch {
      return json({ error: "Endereço não é de uma nota fiscal." }, 400);
    }
    if (!isAllowedTarget(target)) {
      return json({ error: "Endereço não é de uma nota fiscal." }, 400);
    }

    if (!(await withinLimit(req, userId))) {
      return json({ error: "Muitas notas em pouco tempo. Tente de novo mais tarde." }, 429);
    }

    const signal = AbortSignal.timeout(TIMEOUT_MS);
    const res = await fetchReceipt(target, signal);
    if (!res) return json({ error: "A Sefaz mandou para um endereço que não é de nota fiscal." }, 502);
    const bytes = await readLimited(res.body, MAX_PAGE_BYTES);
    if (bytes === null) return json({ error: "A página da nota é grande demais." }, 502);
    let html: string;
    try {
      html = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      html = new TextDecoder("iso-8859-1").decode(bytes);
    }
    return json({ status: res.status, html });
  } catch (e) {
    // O detalhe fica só no log do Supabase.
    console.error("nfce:", e);
    const timedOut = e instanceof DOMException && (e.name === "TimeoutError" || e.name === "AbortError");
    return json(
      { error: timedOut ? "A Sefaz demorou para responder." : "Não deu para abrir a nota agora." },
      timedOut ? 504 : 500,
    );
  }
}

// Nos testes (NFCE_TEST=1) a função não abre um servidor.
if (!Deno.env.get("NFCE_TEST")) Deno.serve(handle);
