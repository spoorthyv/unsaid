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

for u in $(grep -oE 'https://[^"]+' Unsaid/AppLinks.swift); do
  curl -sfL --max-time 20 -o /dev/null "$u" && ok "$u" || no "$u isn't online"
done
server=$(grep -oE 'https://[^"]+workers\.dev' Unsaid/DeckService.swift)
[[ $server == *REPLACE-ME* ]] || { curl -sf --max-time 20 "$server/health" >/dev/null && ok "Server answers" || no "Server isn't answering" }
exit $bad
