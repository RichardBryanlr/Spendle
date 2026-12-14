// Spendle: abre a página da nota fiscal (NFC-e) para a versão web do app.
//
// O navegador não deixa o site do Spendle ler páginas da Sefaz (CORS), então
// a web pede para esta função buscar a página. Só aceita endereços .gov.br
// (sites das Secretarias da Fazenda) e só para usuários logados (o Supabase
// confere o token antes de chamar a função).
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const json = (body: unknown, status = 200) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...cors, "Content-Type": "application/json" },
    });

  try {
    const { url } = await req.json();
    const target = new URL(String(url));
    if (!["http:", "https:"].includes(target.protocol) || !target.hostname.endsWith(".gov.br")) {
      return json({ error: "Endereço não é de uma nota fiscal." }, 400);
    }
    const res = await fetch(target, {
      redirect: "follow",
      headers: {
        "User-Agent":
          "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36",
        "Accept-Language": "pt-BR,pt;q=0.9",
      },
    });
    const bytes = new Uint8Array(await res.arrayBuffer());
    let html: string;
    try {
      html = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      html = new TextDecoder("iso-8859-1").decode(bytes);
    }
    return json({ status: res.status, html });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
