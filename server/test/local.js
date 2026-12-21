// Runs the Worker on http://localhost:8787 under plain Node for simulator testing.
// Uses a fake Claude unless REAL_CLAUDE=1 and ANTHROPIC_API_KEY are set. TEST_MODE is on: Xcode test purchases are accepted.
import http from "node:http";
import worker from "../src/index.js";
import { FakeKV, startFakeClaude } from "./fakes.js";

const fake = process.env.REAL_CLAUDE ? null : await startFakeClaude();
const env = {
  BUNDLE_ID: "com.spoorthyv.unsaid", PRODUCT_ID: "com.spoorthyv.unsaid.category", MODEL: "claude-opus-5-5",
  TEST_MODE: "true", DECKS: new FakeKV(),
  ANTHROPIC_API_KEY: process.env.ANTHROPIC_API_KEY || "fake", ANTHROPIC_BASE_URL: fake?.url,
};
http.createServer(async (req, res) => {
  const chunks = [];
  for await (const c of req) chunks.push(c);
  const request = new Request(`http://localhost:8787${req.url}`, { method: req.method, headers: req.headers, body: req.method === "POST" ? Buffer.concat(chunks) : undefined });
  const waits = [];
  const response = await worker.fetch(request, env, { waitUntil: (p) => waits.push(p) });
  res.writeHead(response.status, Object.fromEntries(response.headers));
  if (response.body) for await (const c of response.body) res.write(c);
  res.end();
  await Promise.all(waits);
  console.log(new Date().toISOString(), req.method, req.url, response.status);
}).listen(8787, () => console.log(`Unsaid server on http://localhost:8787 (${fake ? "fake Claude" : "real Claude"}, TEST_MODE on)`));
