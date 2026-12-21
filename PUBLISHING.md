# Getting Unsaid onto your phone and the App Store

## 1. Run it on your iPhone

1. Open `Unsaid.xcodeproj` in Xcode.
2. Plug in your iPhone, or pick it from the device menu at the top of the window.
   - On the phone, turn on **Settings → Privacy & Security → Developer Mode** the first time.
3. Press **Run** (⌘R). Signing is set to Automatic with your team (`986NK4AQA9`).

## 2. Before you submit

- **Apple Developer Program.** Uploading to the App Store needs a paid membership
  ($99/year) at developer.apple.com/programs. A free account can only run the app on your own phone.
- **The name.** "Taboo" is a Hasbro trademark, and App Review rejects apps that use another
  company's trademarked game name (guideline 5.2.1). That's why this build is called **Unsaid**.
  To use a different name, change `INFOPLIST_KEY_CFBundleDisplayName` in the project's build
  settings, the title in `SetupView.swift`, and the letter on the icon.
  The in-game button still says "Taboo −1". That's a common word, but you can rename it if you
  want no overlap at all.
- **Privacy policy URL.** Required for every app. A short page on your site is enough, for example:
  > Unsaid stores players, scores and word lists only on your device. When you buy a new category,
  > the text you type and your App Store purchase record are sent to our server, which checks the
  > purchase with Apple and asks Anthropic's Claude to write the cards. We keep the cards so we can
  > send them again if the download fails. We don't collect your name, contact details or anything
  > that identifies you, and nothing is used for tracking or advertising.
- **App Privacy answers** (in App Store Connect): **User Content → Other User Content** (the
  category text), used for **App Functionality**, **not linked** to the user, **not used for tracking**.
  Also **Purchases → Purchase History**, same answers. Everything else: not collected.

## The paid "New category" ($0.99)

1. **Paid Apps agreement.** App Store Connect → **Business** → accept the Paid Apps agreement and
   add banking and tax info. In-app purchases don't work, even in TestFlight, until this is done.
2. **Small Business Program.** Apply at developer.apple.com/app-store/small-business-program
   so Apple takes 15% instead of 30%.
3. **Create the product.** Your app → **Monetization → In-App Purchases → +** → **Consumable**,
   product ID `com.spoorthyv.unsaid.category`, reference name "Custom category", price $0.99.
   Add a display name ("Custom category"), a description ("100 cards for a category you describe"),
   and the review screenshot (the New category panel).
4. **Deploy the server** and put its URL in the app: see [server/README.md](server/README.md).
5. **Test on TestFlight** with a Sandbox tester (Users and Access → Sandbox). Sandbox purchases are free.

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
> • Make a deck on anything you can describe (your favorite show, a sport, Pixar movies easy enough for kids) for $0.99
>
> Your players, scores and decks stay on your phone.

## 3. Create the app in App Store Connect

1. appstoreconnect.apple.com → **Apps → +** → New App.
2. Platform iOS, name (must be unique on the store), language, bundle ID `com.spoorthyv.unsaid`
   (register it first under Certificates, IDs & Profiles if it isn't listed), and an SKU such as `unsaid-1`.
3. Category: **Games → Word** (secondary: Family or Trivia).

## 4. Upload a build

In Xcode: choose **Any iOS Device (arm64)** as the destination → **Product → Archive** →
in the Organizer, **Distribute App → App Store Connect → Upload**. Xcode creates the
distribution certificate and profile for you.

Bump `CURRENT_PROJECT_VERSION` (build number) for every new upload, and `MARKETING_VERSION`
for each public release.

## 5. TestFlight, then review

1. The build shows up under **TestFlight** after processing (about 10–30 min). Install it with the
   TestFlight app and play a full game on a real phone.
2. On the app's version page, add:
   - **Screenshots:** iPhone 6.9" (1320×2868). Take them in the iPhone 17 Pro Max / 18 Pro Max
     simulator with ⌘S.
   - Description, keywords, support URL, privacy policy URL, age rating questionnaire (no objectionable content).
   - **Review notes:** "The built-in General category plays without any account. The + button sells
     an optional $0.99 consumable that generates a new 100-card category from the player's prompt
     using Anthropic's Claude. Each purchase makes one category."
   - Attach the in-app purchase to this version (under **In-App Purchases and Subscriptions**) so
     it's reviewed with the build.
3. **Add for Review → Submit.** Reviews usually take a day or two.
