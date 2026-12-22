// In-memory stand-ins for Cloudflare KV and Claude, so the server runs under plain Node.
import http from "node:http";

export class FakeKV {
  constructor() { this.map = new Map(); this.ttl = {}; }
  async get(k, type) { const v = this.map.get(k); return v == null ? null : type === "json" ? JSON.parse(v) : v; }
  async put(k, v, o) { this.map.set(k, v); this.ttl[k] = o?.expirationTtl; }
}

export function fakeDeck(n = 100, title = "Test Deck") {
  return { title, cards: Array.from({ length: n }, (_, i) => ({ word: `Word ${i + 1}`, taboo: ["a", "b", "c", "d", "e"] })) };
}

/// A local server that answers /v1/messages like Claude's streaming API.
export function startFakeClaude({ deck = fakeDeck(), stop = "end_turn", status = 200 } = {}) {
  const calls = [];
  const server = http.createServer((req, res) => {
    let body = "";
    req.on("data", (c) => (body += c));
    req.on("end", () => {
      calls.push(JSON.parse(body));
      if (status !== 200) { res.writeHead(status, { "content-type": "application/json" }); return res.end('{"error":{"message":"nope"}}'); }
      res.writeHead(200, { "content-type": "text/event-stream" });
      const text = JSON.stringify(deck);
      const send = (e) => res.write(`event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`);
      send({ type: "message_start" });
      send({ type: "content_block_start", index: 0, content_block: { type: "text", text: "" } });
      for (let i = 0; i < text.length; i += 400) send({ type: "content_block_delta", index: 0, delta: { type: "text_delta", text: text.slice(i, i + 400) } });
      send({ type: "message_delta", delta: { stop_reason: stop } });
      send({ type: "message_stop" });
      res.end();
    });
  });
  return new Promise((r) => server.listen(0, () => r({ url: `http://127.0.0.1:${server.address().port}`, calls, close: () => server.close() })));
}

/// An unsigned JWS shaped like Xcode's test-store transactions.
export function xcodeTransaction(over = {}) {
  const b = (o) => Buffer.from(JSON.stringify(o)).toString("base64url");
  return `${b({ alg: "ES256" })}.${b({ transactionId: "1000", bundleId: "com.spoorthyv.unsaid", productId: "com.spoorthyv.unsaid.category", environment: "Xcode", ...over })}.sig`;
}
