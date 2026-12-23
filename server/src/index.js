// Unsaid deck server: a Cloudflare Worker.
//
// POST /v1/deck  { "prompt": "90s movies", "transaction": "<StoreKit 2 signed transaction (JWS)>" }
//
// 1. Checks the $0.95 purchase with Apple (App Store Server API).
// 2. If that purchase already has a deck, returns it again (safe retries, never charged twice).
// 3. Otherwise asks Claude for 100 cards, streaming Claude's events straight back to the app
//    (the app already understands that format), and saves the deck under the purchase.
//
// POST /v1/restore  { "transaction": "..." }  returns the deck already made for a purchase, or 404.
// It never calls Claude. A purchase's deck is kept for good, so it can always be restored.
//
// The app finishes (uses up) the purchase only after it has the deck, so a failed or cancelled
// generation leaves the purchase unused and the player can try again for free.
//
// Secrets and settings (see server/README.md):
//   ANTHROPIC_API_KEY  secret   your Claude API key
//   APPLE_ISSUER_ID    secret   App Store Connect API issuer ID
//   APPLE_KEY_ID       secret   App Store Connect in-app purchase key ID
//   APPLE_PRIVATE_KEY  secret   contents of that key's .p8 file
//   BUNDLE_ID, PRODUCT_ID, MODEL          plain settings in wrangler.toml
//   TEST_MODE = "true"                    local testing only: trusts Xcode test-store purchases
//   DECKS                                 KV namespace binding

const CARD_COUNT = 100;
const TABOO_COUNT = 5;
const MAX_PROMPT = 500;
const MIN_CARDS = 30; // fewer than this counts as a failed generation
const PROMPT_TTL = 60 * 60 * 24 * 90; // reuse a deck for the same prompt for 90 days

const SCHEMA = {
  type: "object",
  properties: {
    title: { type: "string" },
    cards: {
      type: "array",
      items: {
        type: "object",
        properties: {
          word: { type: "string" },
          taboo: { type: "array", items: { type: "string" } },
        },
        required: ["word", "taboo"],
        additionalProperties: false,
      },
    },
  },
  required: ["title", "cards"],
  additionalProperties: false,
};

export function buildPrompt(request) {
  return `We are playing a party word game with friends: one player gets their team to say a word without using any of the forbidden words on the card. Make ${CARD_COUNT} cards based on this request from the players:

<request>
${request}
</request>

The request may be a single word or theme ("90s movies"), or a longer description with details about the group, inside jokes or what to include. Follow it as closely as you can while keeping every card playable.

- "title": a short name for this category, 1 to 3 words, like "90s Movies" or "Pixar for Kids".
- For each card, "word": the word or short name (1–3 words) the clue-giver has to get their team to say. It must fit the request and be something this group could reasonably guess.
- For each card, "taboo": exactly ${TABOO_COUNT} forbidden words — the most obvious words someone would use to describe it. Single words where possible. Never repeat the card's word or a part of it.
- Capitalize the first letter of every "word" and "taboo" entry, like "Ice cream", and keep the usual capitals in names, like "Toy Story", "NASA" or "iPhone".

Keep every card PG-13, whatever the request says. Alcohol, scary movies, mild crude humor and dating are fine in passing. Never include sexual acts, genitals, nudity, porn, sex toys or novelties, slurs, outdated or insulting names for a group of people (like "gypsy"), strong swearing, hard drugs, gore, self-harm, or anything sexual about someone under 18. This covers the title and the forbidden words too. If the request asks for something past that line, don't comment on it: make the closest PG-13 version that's still fun to play.

Make all ${CARD_COUNT} words different from each other. Mix easy, medium and hard words, leaning towards fun and recognizable. If the request is narrow, include closely related people, places, things and phrases so you still reach ${CARD_COUNT}.`;
}

// ---------- small helpers ----------

const enc = new TextEncoder();
const dec = new TextDecoder();

function json(status, obj) {
  return new Response(JSON.stringify(obj), {
    status,
    headers: { "content-type": "application/json" },
  });
}
const fail = (status, message) => json(status, { error: { message } });

function b64urlDecode(s) {
  s = s.replace(/-/g, "+").replace(/_/g, "/");
  while (s.length % 4) s += "=";
  return Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
}
function b64urlEncode(bytes) {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
export function decodeJWSPayload(jws) {
  const parts = String(jws || "").split(".");
  if (parts.length !== 3) throw new Error("not a JWS");
  return JSON.parse(dec.decode(b64urlDecode(parts[1])));
}

export function normalizePrompt(p) {
  return p.toLowerCase().replace(/\s+/g, " ").trim();
}
async function sha256(text) {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

// ---------- Apple ----------

async function appStoreJWT(env) {
  const pem = env.APPLE_PRIVATE_KEY.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    b64urlDecode(pem.replace(/\+/g, "-").replace(/\//g, "_")),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );
  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "ES256", kid: env.APPLE_KEY_ID, typ: "JWT" };
  const payload = { iss: env.APPLE_ISSUER_ID, iat: now, exp: now + 600, aud: "appstoreconnect-v1", bid: env.BUNDLE_ID };
  const input = `${b64urlEncode(enc.encode(JSON.stringify(header)))}.${b64urlEncode(enc.encode(JSON.stringify(payload)))}`;
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(input));
  return `${input}.${b64urlEncode(new Uint8Array(sig))}`;
}

/// Returns the transaction as Apple knows it, or throws with a message for the player.
export async function verifyTransaction(jws, env, fetchImpl = fetch) {
  let claimed;
  try {
    claimed = decodeJWSPayload(jws);
  } catch {
    throw Object.assign(new Error("That purchase couldn't be read."), { status: 400 });
  }
  if (!claimed.transactionId) throw Object.assign(new Error("That purchase couldn't be read."), { status: 400 });

  let tx;
  if (claimed.environment === "Xcode") {
    // Xcode's local test store signs purchases itself; Apple has never seen them.
    if (env.TEST_MODE !== "true") throw Object.assign(new Error("Test purchases aren't accepted here."), { status: 403 });
    tx = claimed;
  } else {
    // Ask Apple directly; what comes back over HTTPS from Apple is trusted.
    const host = claimed.environment === "Sandbox" ? "api.storekit-sandbox.itunes.apple.com" : "api.storekit.itunes.apple.com";
    const res = await fetchImpl(`https://${host}/inApps/v1/transactions/${encodeURIComponent(claimed.transactionId)}`, {
      headers: { authorization: `Bearer ${await appStoreJWT(env)}` },
    });
    if (res.status === 404) throw Object.assign(new Error("Apple doesn't recognize that purchase."), { status: 403 });
    if (!res.ok) throw Object.assign(new Error("Couldn't check your purchase with Apple. Try again in a minute."), { status: 502 });
    tx = decodeJWSPayload((await res.json()).signedTransactionInfo);
  }

  if (tx.bundleId !== env.BUNDLE_ID || tx.productId !== env.PRODUCT_ID) {
    throw Object.assign(new Error("That purchase is for something else."), { status: 403 });
  }
  if (tx.revocationDate) throw Object.assign(new Error("That purchase was refunded."), { status: 403 });
  return tx;
}

// ---------- decks ----------

/// A backstop for the PG-13 rule in the prompt. Whole words only. Keep in step with DeckService.swift.
const BLOCKED = /\b(penis(es)?|vaginas?|dildos?|vibrators?|orgasms?|porn|porno|pornography|blowjobs?|handjobs?|boobs?|tits|clitoris|masturbat\w*|fuck\w*|motherfuck\w*|(bull)?shit(s|ty)?|cunts?|sluts?|whores?|gyps(y|ies)|retard(s|ed)?)\b/i;

/// Turns Claude's JSON into a clean deck, or null if it isn't usable.
export function cleanDeck(text) {
  let obj;
  try {
    obj = JSON.parse(text);
  } catch {
    return null;
  }
  const seen = new Set();
  const cards = [];
  for (const c of Array.isArray(obj?.cards) ? obj.cards : []) {
    const word = typeof c?.word === "string" ? c.word.trim() : "";
    const taboo = (Array.isArray(c?.taboo) ? c.taboo : [])
      .filter((t) => typeof t === "string" && t.trim() && !BLOCKED.test(t))
      .map((t) => t.trim())
      .slice(0, TABOO_COUNT);
    if (!word || BLOCKED.test(word) || taboo.length < 3 || seen.has(word.toLowerCase())) continue;
    seen.add(word.toLowerCase());
    cards.push({ word, taboo });
  }
  if (cards.length < MIN_CARDS) return null;
  const title = typeof obj.title === "string" && obj.title.trim() && !BLOCKED.test(obj.title) ? obj.title.trim().slice(0, 40) : null;
  return { title, cards };
}

/// A saved deck, sent in the same event format as a live Claude stream.
function replay(deck) {
  const events = [
    { type: "content_block_delta", delta: { type: "text_delta", text: JSON.stringify(deck) } },
    { type: "message_delta", delta: { stop_reason: "end_turn" } },
    { type: "message_stop" },
  ];
  const body = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join("");
  return new Response(body, { headers: { "content-type": "text/event-stream", "x-unsaid-cached": "1" } });
}

/// Reads Claude's event stream piece by piece, keeping the full text and stop reason.
function collector() {
  const decoder = new TextDecoder();
  let buf = "";
  const got = { text: "", stop: null };
  return {
    got,
    push(bytes) {
      buf += decoder.decode(bytes, { stream: true });
      let i;
      while ((i = buf.indexOf("\n")) >= 0) {
        const line = buf.slice(0, i).trim();
        buf = buf.slice(i + 1);
        if (!line.startsWith("data:")) continue;
        let ev;
        try { ev = JSON.parse(line.slice(5)); } catch { continue; }
        if (ev.type === "content_block_start" && ev.content_block?.type === "fallback") got.text = "";
        if (ev.type === "content_block_delta" && ev.delta?.type === "text_delta") got.text += ev.delta.text;
        if (ev.type === "message_delta" && ev.delta?.stop_reason) got.stop = ev.delta.stop_reason;
      }
    },
  };
}

// ---------- handler ----------

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname === "/health") return json(200, { ok: true });
    const restoring = url.pathname === "/v1/restore";
    if ((url.pathname !== "/v1/deck" && !restoring) || request.method !== "POST") return fail(404, "Not found.");

    let body;
    try {
      body = await request.json();
    } catch {
      return fail(400, "Bad request.");
    }
    const prompt = typeof body?.prompt === "string" ? body.prompt.trim() : "";
    if (!prompt && !restoring) return fail(400, "Type a word or a prompt first.");
    if (prompt.length > MAX_PROMPT) return fail(400, `Keep it under ${MAX_PROMPT} characters.`);

    let tx;
    try {
      tx = await verifyTransaction(body.transaction, env);
    } catch (e) {
      return fail(e.status || 400, e.message);
    }

    // Already delivered for this purchase: send the same deck again.
    const txKey = `tx:${tx.transactionId}`;
    const delivered = await env.DECKS.get(txKey, "json");
    if (restoring) return delivered ? json(200, delivered) : fail(404, "No cards for that purchase.");
    if (delivered) return replay(delivered);

    // Someone already asked for exactly this: reuse it (no Claude cost, instant).
    const promptKey = `prompt:${await sha256(normalizePrompt(prompt))}`;
    const cached = await env.DECKS.get(promptKey, "json");
    if (cached) {
      await env.DECKS.put(txKey, JSON.stringify(cached));
      return replay(cached);
    }

    const upstream = await fetch(`${env.ANTHROPIC_BASE_URL || "https://api.anthropic.com"}/v1/messages`, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        "x-api-key": env.ANTHROPIC_API_KEY,
        "anthropic-version": "2023-06-01",
        "anthropic-beta": "server-side-fallback-2026-07-01",
      },
      body: JSON.stringify({
        model: env.MODEL || "claude-opus-5-5",
        max_tokens: 32000,
        stream: true,
        fallbacks: "default",
        output_config: { effort: "low", format: { type: "json_schema", schema: SCHEMA } },
        messages: [{ role: "user", content: buildPrompt(prompt) }],
      }),
    });
    if (!upstream.ok || !upstream.body) {
      console.log("anthropic error", upstream.status, await upstream.text().catch(() => ""));
      return fail(502, upstream.status === 429 || upstream.status >= 500
        ? "The word generator is busy right now. Try again in a minute — you won't be charged again."
        : "Couldn't make your words. Try again — you won't be charged again.");
    }

    // Pass Claude's stream on to the app while keeping a copy, and save the deck before closing it,
    // so the app never finishes a purchase the server has no cards for.
    // This has to go through our own code: if the response is Claude's body (or a tee() of it), Cloudflare
    // counts the request as over right away and cancels waitUntil 30 seconds later, before Claude is done.
    let toApp, gone = false;
    const stream = new ReadableStream({
      start(controller) { toApp = controller; },
      cancel() { gone = true; }, // the app went away; keep reading so the deck can still be saved
    });
    ctx.waitUntil((async () => {
      const copy = collector();
      try {
        for await (const chunk of upstream.body) {
          if (!gone) toApp.enqueue(chunk);
          copy.push(chunk);
        }
      } catch (e) {
        console.log("stream broke", String(e));
        if (!gone) toApp.error(e);
        return;
      }
      try {
        await save(copy.got);
      } catch (e) {
        console.log("save failed", String(e));
      }
      if (!gone) toApp.close();
    })());

    // Never logs the words themselves, only what happened.
    async function save({ text, stop }) {
      if (stop !== "end_turn") return console.log("not saved: stopped early", stop, text.length);
      const deck = cleanDeck(text);
      if (!deck) return console.log("not saved: unusable cards", text.length);
      await env.DECKS.put(txKey, JSON.stringify(deck));
      await env.DECKS.put(promptKey, JSON.stringify(deck), { expirationTtl: PROMPT_TTL });
      console.log("saved", deck.cards.length, "cards");
    }

    return new Response(stream, { headers: { "content-type": "text/event-stream" } });
  },
};
