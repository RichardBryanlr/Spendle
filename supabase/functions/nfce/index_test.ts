// Testes da função nfce, sem rede: o fetch é trocado por respostas falsas.
// Rode com: NFCE_TEST=1 deno test --allow-env supabase/functions/nfce
import { handle, isAllowedTarget } from "./index.ts";

Deno.env.set("SUPABASE_URL", "https://projeto.supabase.co");
Deno.env.set("SUPABASE_ANON_KEY", "chave-publica");

function check(cond: unknown, what: string) {
  if (!cond) throw new Error(`FALHOU: ${what}`);
}

type Route = (url: URL, init?: RequestInit) => Response | Promise<Response>;
const realFetch = globalThis.fetch;
let calls: string[] = [];

function mockFetch(routes: Record<string, Route>, rpc: () => Response = () => Response.json(true)) {
  calls = [];
  globalThis.fetch = (async (input: string | URL | Request, init?: RequestInit) => {
    const url = new URL(input instanceof Request ? input.url : String(input));
    calls.push(url.href);
    if (url.href === "https://projeto.supabase.co/auth/v1/user") {
      const auth = new Headers(init?.headers).get("Authorization");
      return auth === "Bearer token-bom"
        ? Response.json({ id: "u1" })
        : new Response("{}", { status: 401 });
    }
    if (url.href === "https://projeto.supabase.co/rest/v1/rpc/nfce_allow") return rpc();
    const route = routes[url.href];
    if (!route) throw new Error(`pedido inesperado: ${url.href}`);
    return await route(url, init);
  }) as typeof fetch;
}

function post(body: unknown, token = "token-bom", extra: Record<string, string> = {}) {
  return new Request("https://projeto.supabase.co/functions/v1/nfce", {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json", ...extra },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

const nota = "https://www.sefaz.rs.gov.br/NFCE/NFCE-COM.aspx?p=123";

Deno.test("só endereços da Sefaz", () => {
  check(isAllowedTarget(new URL(nota)), "sefaz https");
  check(isAllowedTarget(new URL("http://nfce.fazenda.sp.gov.br/x")), "sefaz http");
  check(!isAllowedTarget(new URL("https://evil.com/?x=.gov.br")), "outro site");
  check(!isAllowedTarget(new URL("https://gov.br.evil.com/")), "gov.br no meio");
  check(!isAllowedTarget(new URL("https://sefaz.gov.br.evil.com/")), "gov.br no meio 2");
  check(!isAllowedTarget(new URL("https://user:senha@sefaz.rs.gov.br/")), "com senha");
  check(!isAllowedTarget(new URL("https://sefaz.rs.gov.br:8443/")), "porta diferente");
  check(!isAllowedTarget(new URL("file:///etc/passwd")), "arquivo");
  check(!isAllowedTarget(new URL("https://127.0.0.1/")), "IP");
});

Deno.test("sem login, não abre nada", async () => {
  mockFetch({});
  const r1 = await handle(post({ url: nota }, "chave-publica"));
  check(r1.status === 401, "chave pública não basta");
  const r2 = await handle(new Request("https://x/functions/v1/nfce", { method: "POST", body: "{}" }));
  check(r2.status === 401, "sem cabeçalho");
  check(!calls.includes(nota), "não buscou a nota");
});

Deno.test("logado, abre a nota", async () => {
  mockFetch({ [nota]: () => new Response("<html>nota ção</html>") });
  const r = await handle(post({ url: nota }));
  check(r.status === 200, "status 200");
  const body = await r.json();
  check(body.html === "<html>nota ção</html>", "devolve o html");
});

Deno.test("endereço que não é da Sefaz", async () => {
  mockFetch({});
  check((await handle(post({ url: "https://evil.com/" }))).status === 400, "evil.com");
  check((await handle(post({ url: 42 }))).status === 400, "não é texto");
  check((await handle(post("não é json"))).status === 400, "não é json");
  check((await handle(post({ url: "https://sefaz.rs.gov.br/" + "a".repeat(3000) }))).status === 400, "endereço longo");
});

Deno.test("redirecionamento para fora do .gov.br é bloqueado", async () => {
  mockFetch({
    [nota]: () => new Response(null, { status: 302, headers: { Location: "https://evil.com/roubo" } }),
  });
  const r = await handle(post({ url: nota }));
  check(r.status === 502, "502");
  check(!calls.includes("https://evil.com/roubo"), "não seguiu");
});

Deno.test("redirecionamento dentro do .gov.br é seguido", async () => {
  const destino = "https://dfe-portal.svrs.rs.gov.br/nfce/x";
  mockFetch({
    [nota]: () => new Response(null, { status: 301, headers: { Location: destino } }),
    [destino]: () => new Response("<html>ok</html>"),
  });
  const r = await handle(post({ url: nota }));
  check(r.status === 200 && (await r.json()).html === "<html>ok</html>", "seguiu");
});

Deno.test("muitos redirecionamentos param", async () => {
  mockFetch({
    [nota]: (u) => new Response(null, { status: 302, headers: { Location: u.href } }),
  });
  check((await handle(post({ url: nota }))).status === 502, "laço");
});

Deno.test("limite por hora", async () => {
  mockFetch({ [nota]: () => new Response("x") }, () => Response.json(false));
  const r = await handle(post({ url: nota }));
  check(r.status === 429, "429");
  check(!calls.includes(nota), "não buscou a nota");
});

Deno.test("limite de reserva quando a migração 0014 não rodou", async () => {
  mockFetch({ [nota]: () => new Response("x") }, () => new Response("{}", { status: 404 }));
  let last = 0;
  for (let i = 0; i < 61; i++) last = (await handle(post({ url: nota }))).status;
  check(last === 429, "a 61ª é barrada");
});

Deno.test("página grande demais", async () => {
  mockFetch({ [nota]: () => new Response(new Uint8Array(3 * 1024 * 1024)) });
  check((await handle(post({ url: nota }))).status === 502, "502");
});

Deno.test("pedido grande demais", async () => {
  mockFetch({});
  const r = await handle(post({ url: nota, x: "a".repeat(10_000) }));
  check(r.status === 413, "413");
});

Deno.test("erro interno não vaza detalhes", async () => {
  mockFetch({ [nota]: () => { throw new Error("segredo interno 10.0.0.5"); } });
  const r = await handle(post({ url: nota }));
  const text = await r.text();
  check(r.status === 500, "500");
  check(!text.includes("segredo") && !text.includes("10.0.0.5"), "sem detalhe");
});

Deno.test("só POST", async () => {
  mockFetch({});
  const r = await handle(new Request("https://x/", { method: "GET", headers: { Authorization: "Bearer token-bom" } }));
  check(r.status === 405, "405");
});

Deno.test("restaurar fetch", () => {
  globalThis.fetch = realFetch;
});
