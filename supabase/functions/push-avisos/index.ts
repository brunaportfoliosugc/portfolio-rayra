// Envia os avisos no celular. Chamada pelo relógio do banco (a cada minuto) e pelo botão "Testar".
// Publicar com "Verify JWT" DESLIGADO: a própria função confere quem está chamando.
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const JANELA_MS = 6 * 3600 * 1000; // aviso atrasado em mais de 6h é descartado

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ ok: false, error: "method_not_allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL")!;
  const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  const { data: seg, error: erroSeg } = await admin.rpc("push_segredos");
  if (erroSeg || !seg?.push_vapid_privada || !seg?.push_vapid_publica) return json({ ok: false, error: "chaves_nao_configuradas" }, 500);

  const autorizacao = req.headers.get("Authorization") || "";
  const relogio = !!seg.push_cron_secret && autorizacao === `Bearer ${seg.push_cron_secret}`;
  if (!relogio) {
    const chave = req.headers.get("apikey") || Deno.env.get("SUPABASE_ANON_KEY")!;
    const usuario = createClient(url, chave, { global: { headers: { Authorization: autorizacao } } });
    const { data: dona } = await usuario.rpc("is_owner");
    if (dona !== true) return json({ ok: false, error: "unauthorized" }, 401);
  }

  webpush.setVapidDetails("https://portfolio-rayra.pages.dev", seg.push_vapid_publica, seg.push_vapid_privada);
  const corpo = await req.json().catch(() => ({}));
  const { data: aparelhos, error } = await admin.from("painel_push_assinaturas").select("id, endpoint, p256dh, auth");
  if (error) return json({ ok: false, error: "db_error" }, 500);

  async function enviar(payload: Record<string, unknown>) {
    let enviadas = 0, falhas = 0;
    await Promise.all((aparelhos || []).map(async (a) => {
      try {
        await webpush.sendNotification({ endpoint: a.endpoint, keys: { p256dh: a.p256dh, auth: a.auth } }, JSON.stringify(payload), { TTL: 3600, urgency: "high" });
        enviadas++;
      } catch (e) {
        const status = (e as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) await admin.from("painel_push_assinaturas").delete().eq("id", a.id);
        else { falhas++; console.error("Falha no push:", status, (e as Error).message); }
      }
    }));
    return { enviadas, falhas };
  }

  if (!relogio && corpo.acao === "testar") {
    return json({ ok: true, ...(await enviar({ titulo: "Notificação de teste", corpo: "Deu certo! Os avisos vão chegar assim.", tag: "teste", url: "/painel/" })) });
  }
  if (!aparelhos?.length) return json({ ok: true, aparelhos: 0 });

  const agora = new Date();
  // reserva num UPDATE só, pra duas rodadas não mandarem o mesmo aviso
  const { data: devidos, error: erroAvisos } = await admin.from("painel_avisos")
    .update({ enviado_em: agora.toISOString() })
    .eq("ativo", true).is("enviado_em", null)
    .lte("quando", agora.toISOString())
    .gte("quando", new Date(agora.getTime() - JANELA_MS).toISOString())
    .select("id, titulo, corpo");
  if (erroAvisos) return json({ ok: false, error: "db_error" }, 500);

  for (const aviso of devidos || []) {
    const r = await enviar({ titulo: aviso.titulo, corpo: aviso.corpo || "Aviso do seu painel", tag: `aviso-${aviso.id}`, url: "/painel/" });
    if (!r.enviadas && r.falhas) await admin.from("painel_avisos").update({ enviado_em: null }).eq("id", aviso.id);
  }
  return json({ ok: true, avisos: devidos?.length || 0 });
});
