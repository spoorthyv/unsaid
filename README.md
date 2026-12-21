# Unsaid

A party word game for iPhone, built in SwiftUI. One player gets their team to say the word on the card
without using any of the five forbidden words before the timer runs out.

- Teams or solo play, 30–120 second turns
- Swipe right for "Got it", left for a slip-up, or use the buttons
- Undo, pause, fix results after each turn, extra rounds and sudden death
- 100 built-in cards; new themed decks written by Claude with your own Anthropic API key (kept in the Keychain)

## Run it

Open `Unsaid.xcodeproj` in Xcode (iOS 17 or later) and press Run.

See [PUBLISHING.md](PUBLISHING.md) for App Store steps.

## Fonts

The app bundles [Instrument Serif](https://github.com/Instrument/instrument-serif) and
[Inter UI 2.5](https://github.com/rsms/inter), both under the SIL Open Font License 1.1.
Their licences are in [`Unsaid/Fonts`](Unsaid/Fonts).
