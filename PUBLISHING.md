# Getting Unsaid onto the App Store

Do these in order. Start step 1 first: Apple can take a day or more to approve it.
Run `scripts/check-release.sh` any time to see what's still missing.

## 1. Apple account and money

1. **Apple Developer Program:** developer.apple.com/programs, $99 a year. Needed to upload anything.
2. **Paid Apps agreement:** App Store Connect → **Business** → accept it and add banking and tax info.
   The $0.95 purchase doesn't work, even in TestFlight, until this is done.
3. **Small Business Program:** developer.apple.com/app-store/small-business-program. Apple takes 15% instead of 30%.

## 2. Web pages

The privacy policy and support page are in `docs/`. The app links to both, and Apple requires them.

1. Read the policy through: it's a promise about what the app does. The support address is in both pages.
2. On GitHub, turn on **Settings → Pages → Deploy from a branch → main, /docs**. They should appear at
   `https://www.spoorthyv.com/unsaid/privacy.html` and `.../support.html`.
   If the addresses differ, change `Unsaid/AppLinks.swift`.

## 3. The app and its purchase, in App Store Connect

1. **Apps → + → New App:** iOS, bundle ID `com.spoorthyv.unsaid`, SKU `unsaid-1`.
   Category: **Games → Word**, second category Family or Trivia.
2. **Monetization → In-App Purchases → + → Consumable:** product ID `com.spoorthyv.unsaid.category`,
   reference name and display name "Custom Category", price $0.95, description "100 cards for a category
   you describe", review screenshot `screenshots/4-make-a-category.jpg`.

3. **iCloud saving** is on (`Unsaid.entitlements`; it needs the paid membership). Once purchases work, buy a test
   category, delete the app, reinstall it, and check that it comes back. Try it again with iCloud off, using
   **+ → Restore Purchases**.

## 4. The server

Follow [server/README.md](server/README.md). It needs a Cloudflare account, a Claude API key with credits,
and an In-App Purchase key from App Store Connect. Then put its address in `Unsaid/DeckService.swift`.
Set a monthly spending limit in the Claude Console.

## 5. Upload and test

1. `scripts/check-release.sh` should show all ticks.
2. In Xcode: **Any iOS Device (arm64)** → **Product → Archive** → **Distribute App → App Store Connect → Upload**.
   Raise `CURRENT_PROJECT_VERSION` for every new upload, and `MARKETING_VERSION` for each public release.
3. Install it from **TestFlight**. Play a full game and make a category (TestFlight purchases are free).
   This is the first time the real server, real Claude and Apple's purchase check all run together.

## 6. Submit

1. **Screenshots:** the five in `screenshots/`, 1320 × 2868 (the large size), plus copies resized to
   1206 × 2622 (the medium size, which Apple requires). Upload both in Media Manager. From April 2027, Apple also
   wants iPhone Duo screenshots for apps built with the iOS 27.1 SDK or later.
2. **Privacy policy URL** and **Support URL:** the two pages from step 2.
3. **App Privacy:** **User Content → Other User Content** and **Purchases → Purchase History**. For both:
   App Functionality, not linked to the user, not used for tracking. Everything else: not collected.
4. **Age rating:** 13+. "Infrequent" for crude humor, horror, alcohol, suggestive themes and weapons, because
   custom categories can touch on them; none or no for everything else. The server keeps cards PG-13 (the rule
   and the blocked words are in `server/src/index.js`; the app repeats the blocked words in `DeckService.swift`).
5. **Attach the in-app purchase** to this version, so it's reviewed with the app.
6. **Review notes:**
   > The built-in General category plays without an account. The + button sells an optional $0.95
   > consumable that makes a 100-card category from the player's description, using Anthropic's Claude.
   > Before the first one, the app says what is sent and to whom, and asks permission. Claude declines
   > unsafe requests. Players can report a card with "Report a Problem" in the ••• menu at the top of the home page.
7. **Add for Review → Submit.**
8. **Right after release, buy one category yourself.** Apple's live purchase check seems to refuse the server's keys
   until an app is out; TestFlight and App Review use the sandbox check, which works. If the purchase fails, it's
   kept and can be retried without paying again.

## The name

"Taboo" is a Hasbro trademark, and Apple rejects apps that use another company's game name (guideline 5.2.1).
Keep it out of the app, the listing and the screenshots. Breaking a rule in the game is called "Busted".

## Store listing (ready to paste)

App Store search reads only the **name**, **subtitle** and **keywords** (not the description).
Keep "Taboo" and other games' names (Catch Phrase, Heads Up) out of all of these and the
screenshots: guideline 2.3.7 bans trademarked terms in metadata.

| Field | Limit | Text |
|---|---|---|
| Name | 30 | `Unsaid: Party Word Game` |
| Subtitle | 30 | `Guess the word, don't say it` |
| Keywords | 100 | `forbidden,guess,clue,charades,team,group,friends,describe,banned,family,adult,phrase,icebreaker` |

Keywords tips: separate with commas and no spaces, and skip words already in the name or
subtitle (Apple counts those automatically), plurals, and "app".

**Promotional text** (170, can change anytime without review):
> Pass the phone, beat the clock, and get your team to say the word without using any of the five forbidden ones.

**Description:**
> Unsaid is a fast party word game for game night. One player describes the word on the card
> while the timer runs, but five obvious words are off limits. Say one and you lose a point.
>
> • Play in two teams or every player for themselves
> • Swipe right when your team gets it, left if you slipped up
> • 30, 60, 90 or 120 second turns, with countdown beeps
> • Fix mistakes after each turn, play extra rounds, and settle ties with sudden death
> • 100 built-in cards to start, no account needed
> • Make a category about anything you can describe (your favorite show, a sport, famous dogs) with an in-app purchase. AI writes 100 cards for it.
>
> Your players and scores stay on your phone. Categories you buy are saved to your iCloud, so they come back on a new phone.

## Running it on your iPhone

1. Open `Unsaid.xcodeproj` in Xcode.
2. Plug in your iPhone, or pick it from the device menu at the top of the window.
   - On the phone, turn on **Settings → Privacy & Security → Developer Mode** the first time.
3. Press **Run** (⌘R). Signing is set to Automatic with your team (`986NK4AQA9`).
