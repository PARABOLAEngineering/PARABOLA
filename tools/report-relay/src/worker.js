// PARABOLA report relay: receives anonymous problem/bug/idea reports from the
// app and emails them to the maintainer through Cloudflare Email Service.
// The maintainer's address is a secret (REPORT_TO), never in this repo.
// Nothing identifying is added: the sender's IP is used only for the rate
// limit and is not stored or forwarded.

const KINDS = new Set(["problem", "bug", "idea"]);
const MAX_MESSAGE = 8000;
const MAX_BODY_BYTES = 16384;
const EMAIL_RE = /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/;

// Header-safe one-line text: no CR/LF (header injection), bounded length.
const oneLine = (s, max) => String(s).replace(/[\r\n\t]+/g, " ").trim().slice(0, max);

/** Validates an app report. Returns {report} | {spam: true} | {error}. */
export function parseReport(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return { error: "expected a JSON object" };
  }
  // Honeypot: the app always sends it empty; form bots fill it in.
  if (data.website) return { spam: true };
  if (!KINDS.has(data.kind)) return { error: "unknown kind" };
  const message = typeof data.message === "string" ? data.message.trim() : "";
  if (message.length < 5) return { error: "message too short" };
  if (message.length > MAX_MESSAGE) return { error: "message too long" };
  let replyTo = typeof data.email === "string" ? data.email.trim() : "";
  if (replyTo.length > 254 || !EMAIL_RE.test(replyTo)) replyTo = "";
  const version = oneLine(typeof data.version === "string" ? data.version : "unknown", 60);
  return {
    report: {
      kind: data.kind,
      replyTo,
      subject: oneLine(`PARABOLA ${data.kind} report (${version})`, 120),
      text:
        message +
        "\n\n--\n" +
        (replyTo
          ? `Sent from the PARABOLA app. The person asked for replies at ${replyTo}.`
          : "Sent anonymously from the PARABOLA app; there is no way to reply."),
    },
  };
}

const json = (status, body) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json" },
  });

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== "/report") return json(404, { success: false });
    if (request.method !== "POST") return json(405, { success: false });

    const ip = request.headers.get("CF-Connecting-IP") ?? "unknown";
    const { success: allowed } = await env.REPORT_LIMITER.limit({ key: ip });
    if (!allowed) return json(429, { success: false, error: "too many reports" });

    const raw = await request.text();
    if (raw.length > MAX_BODY_BYTES) return json(413, { success: false });
    let data;
    try {
      data = JSON.parse(raw);
    } catch {
      return json(400, { success: false, error: "invalid JSON" });
    }
    const parsed = parseReport(data);
    if (parsed.spam) return json(200, { success: true }); // don't tip off bots
    if (parsed.error) return json(400, { success: false, error: parsed.error });

    const { report } = parsed;
    try {
      await env.REPORTS.send({
        to: env.REPORT_TO,
        from: env.SENDER,
        subject: report.subject,
        text: report.text,
        ...(report.replyTo ? { replyTo: report.replyTo } : {}),
      });
    } catch (e) {
      console.error("send failed", e?.code ?? "", e?.message ?? e);
      return json(502, { success: false, error: "could not send" });
    }
    return json(200, { success: true });
  },
};
