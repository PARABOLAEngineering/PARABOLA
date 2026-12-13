import test from "node:test";
import assert from "node:assert/strict";
import worker, { parseReport } from "../src/worker.js";

const env = (over = {}) => {
  const sent = [];
  let calls = 0;
  return {
    sent,
    REPORT_TO: "inbox@example.org",
    SENDER: "reports@puzzlebox.dev",
    REPORT_LIMITER: { limit: async () => ({ success: ++calls <= 3 }) },
    REPORTS: { send: async (m) => { sent.push(m); return { messageId: "x" }; } },
    ...over,
  };
};
const post = (body, path = "/report") =>
  new Request(`https://reports.puzzlebox.dev${path}`, {
    method: "POST",
    headers: { "CF-Connecting-IP": "203.0.113.9" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

test("anonymous report is emailed without IP or reply-to", async () => {
  const e = env();
  const res = await worker.fetch(post({ kind: "bug", version: "1.0.0 (build 130)", message: "Wheel froze" }), e);
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { success: true });
  assert.equal(e.sent.length, 1);
  const m = e.sent[0];
  assert.equal(m.to, "inbox@example.org");
  assert.equal(m.subject, "PARABOLA bug report (1.0.0 (build 130))");
  assert.equal(m.replyTo, undefined);
  assert.ok(!JSON.stringify(m).includes("203.0.113.9"));
  assert.match(m.text, /no way to reply/);
});

test("reply address passes through only when valid", () => {
  assert.equal(parseReport({ kind: "idea", message: "More lots please", email: "a@b.co" }).report.replyTo, "a@b.co");
  assert.equal(parseReport({ kind: "idea", message: "More lots please", email: "nope" }).report.replyTo, "");
});

test("header injection and junk are refused", () => {
  const r = parseReport({ kind: "problem", message: "hello there", version: "1\r\nBcc: x@y.z" });
  assert.ok(!r.report.subject.includes("\n"));
  assert.ok(parseReport({ kind: "rant", message: "hello there" }).error);
  assert.ok(parseReport({ kind: "bug", message: "hi" }).error);
  assert.ok(parseReport([1]).error);
  assert.ok(parseReport({ kind: "bug", message: "x".repeat(8001) }).error);
});

test("honeypot, bad JSON, wrong path/method, size and rate limits", async () => {
  const e = env();
  const hp = await worker.fetch(post({ kind: "bug", message: "buy pills now", website: "spam.example" }), e);
  assert.equal(hp.status, 200);
  assert.equal(e.sent.length, 0);
  assert.equal((await worker.fetch(post("{nope"), env())).status, 400);
  assert.equal((await worker.fetch(post({}, "/other"), env())).status, 404);
  assert.equal((await worker.fetch(new Request("https://reports.puzzlebox.dev/report"), env())).status, 405);
  assert.equal((await worker.fetch(post("x".repeat(17000)), env())).status, 413);
  const limited = env();
  const ok = { kind: "bug", message: "same thing again" };
  for (let i = 0; i < 3; i++) assert.equal((await worker.fetch(post(ok), limited)).status, 200);
  assert.equal((await worker.fetch(post(ok), limited)).status, 429);
});

test("a failed send is reported, not swallowed", async () => {
  const e = env({ REPORTS: { send: async () => { throw Object.assign(new Error("nope"), { code: "E_X" }); } } });
  const res = await worker.fetch(post({ kind: "bug", message: "Wheel froze" }), e);
  assert.equal(res.status, 502);
});
