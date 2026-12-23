# Unsaid deck server

A small Cloudflare Worker behind the app's paid **New category** button.

1. The app buys the $0.95 `com.spoorthyv.unsaid.category` in-app purchase and sends the signed purchase plus the player's prompt to `POST /v1/deck`.
2. The server asks Apple (App Store Server API) whether that purchase is real, for this app, and not refunded.
3. If that purchase already has a deck, the server sends the same deck again. Retries are free and never charge twice.
4. If anyone has already asked for exactly this prompt, the server reuses that deck. It costs nothing and is instant.
5. Otherwise it asks Claude (Opus 5.5, low effort, structured JSON) for 100 cards and a short title, streams the answer to the app, and saves it.

`POST /v1/restore` takes only the signed purchase and sends back the deck already made for it, or a 404. The app's **Restore Purchases** link uses it. It never calls Claude. A purchase's deck is kept for good; the per-prompt copy lasts 90 days.

The app marks the purchase as used only after it has saved the deck. If a generation fails or is cancelled, the player's next try reuses the same purchase.

**Cost:** about 7¢ of Claude usage per new category on Opus 5.5, and nothing for repeated prompts. Workers and KV free tiers cover the rest at small scale.

## Deploy (about 15 minutes)

You need a Cloudflare account (free), a Claude Console account with credits, and App Store Connect access.

```bash
cd server
npx wrangler login
npx wrangler kv namespace create DECKS        # paste the printed id into wrangler.toml
npx wrangler secret put ANTHROPIC_API_KEY      # from platform.claude.com → API keys
npx wrangler secret put APPLE_ISSUER_ID        # App Store Connect → Users and Access → Integrations → In-App Purchase
npx wrangler secret put APPLE_KEY_ID           # same page: generate an In-App Purchase key
npx wrangler secret put APPLE_PRIVATE_KEY < ~/Downloads/SubscriptionKey_*.p8   # the key file from that page
npx wrangler deploy
```

`deploy` prints your URL, like `https://unsaid-api.<you>.workers.dev`. Put it in `serverURL` in `Unsaid/DeckService.swift`, replacing the `REPLACE-ME` placeholder. Check it's up with `curl https://unsaid-api.<you>.workers.dev/health`.

**Never set `TEST_MODE` on the deployed server.** It accepts Xcode's fake test-store purchases, so anyone could generate decks for free.

To switch models, change `MODEL` in `wrangler.toml` (for example `claude-sonnet-5-5`) and deploy again. The app doesn't need an update.

## Test locally

```bash
cd server
npm test           # 12 tests with a fake Claude and fake Apple; no network, no keys
npm run local      # serves http://localhost:8787 with a fake Claude and TEST_MODE on
```

With `npm run local` running, open the project in Xcode and press Run. The shared scheme uses `Unsaid.storekit`, Xcode's free test store, so **+ → Generate for $0.95 → Purchase** goes through without real money. In the simulator, debug builds talk to `localhost:8787`.

To try real Claude locally, run `REAL_CLAUDE=1 ANTHROPIC_API_KEY=… npm run local`. Each generation costs real money, about 7¢.
