# Unsaid

A party word game for iPhone, built in SwiftUI. One player gets their team to say the word on the card
without using any of the five forbidden words before the timer runs out.

- Teams or individual play, 30–120 second turns
- Swipe right for "Got it", left for a slip-up, or use the buttons
- Undo, pause, fix results after each turn, extra rounds and sudden death
- 100 built-in cards; new categories from any word or prompt, written by Claude, for $0.99 each (in-app purchase)

## Run it

Open `Unsaid.xcodeproj` in Xcode (iOS 17 or later) and press Run. The shared scheme uses
`Unsaid.storekit`, Xcode's free test store, for the $0.99 purchase.

New categories come from the small server in [server/](server/README.md). Run `npm run local` there
for a local test server with a fake Claude.

See [PUBLISHING.md](PUBLISHING.md) for App Store steps.

## Fonts

The app bundles [Instrument Serif](https://github.com/Instrument/instrument-serif) and
[Inter UI 2.5](https://github.com/rsms/inter), both under the SIL Open Font License 1.1.
Their licences are in [`Unsaid/Fonts`](Unsaid/Fonts).
