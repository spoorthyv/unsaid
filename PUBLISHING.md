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
  > Unsaid stores players, scores and word lists only on your device. If you add an Anthropic
  > API key, it is kept in your device's Keychain, and the category name you type is sent to
  > Anthropic (api.anthropic.com) to write cards. Nothing else is collected or shared.
- **App Privacy answers** (in App Store Connect): the developer collects no data. Say so, and
  mention in review notes that the optional Claude feature sends the theme text to Anthropic
  using the user's own key.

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
> • Make a deck on any theme (your favorite show, your office, your city) with Claude, using your own Anthropic API key
>
> Everything stays on your phone.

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
   - **Review notes:** "The built-in General category plays without any account. New categories are
     optional and use the player's own Anthropic API key, which is stored in the Keychain."
3. **Add for Review → Submit.** Reviews usually take a day or two.
