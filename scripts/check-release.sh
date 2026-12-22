#!/bin/zsh
# Run before uploading to the App Store. Fails if anything still has a placeholder or isn't online.
cd "${0:A:h}/.." || exit 1
bad=0
ok() { print "✓ $1" }
no() { print "✗ $1"; bad=1 }

grep -q "REPLACE-ME" Unsaid/DeckService.swift && no "Server address is still a placeholder (Unsaid/DeckService.swift)" || ok "Server address is set"
grep -q "REPLACE_WITH" server/wrangler.toml && no "Cloudflare storage id is still a placeholder (server/wrangler.toml)" || ok "Cloudflare storage id is set"
grep -rq "CONTACT_EMAIL" docs && no "Contact email is still a placeholder (docs/)" || ok "Contact email is set"
grep -q "TEST_MODE" server/wrangler.toml && no "TEST_MODE must not be set on the deployed server" || ok "TEST_MODE is off"

[[ $(grep -c 'CODE_SIGN_ENTITLEMENTS = Unsaid.entitlements' Unsaid.xcodeproj/project.pbxproj) == 2 ]] && ok "iCloud saving is on" || no "iCloud saving is off (PUBLISHING.md, step 3)"

for u in $(grep -oE 'https://[^"]+' Unsaid/AppLinks.swift); do
  curl -sfL --max-time 20 -o /dev/null "$u" && ok "$u" || no "$u isn't online"
done
server=$(grep -oE 'https://[^"]+workers\.dev' Unsaid/DeckService.swift)
[[ $server == *REPLACE-ME* ]] || { curl -sf --max-time 20 "$server/health" >/dev/null && ok "Server answers" || no "Server isn't answering" }
# Lists the names of the server's keys, never the keys themselves.
keys=$(cd server && npx wrangler secret list 2>/dev/null)
for k in ANTHROPIC_API_KEY APPLE_ISSUER_ID APPLE_KEY_ID APPLE_PRIVATE_KEY; do
  [[ $keys == *\"$k\"* ]] && ok "$k is on the server" || no "$k isn't on the server (or you're signed out of Cloudflare)"
done
exit $bad
