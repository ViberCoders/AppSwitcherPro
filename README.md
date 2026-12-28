<img src="docs/icon.png" width="96" alt="AppSwitcherPro icon">

# AppSwitcherPro

A linear app switcher with Control Center right below the cards, for iOS 15 on rootless jailbreaks (Dopamine).

> **Status: 1.0.0 beta 10.** Runs on iOS 15.1 (iPhone SE) and 15.8.6 (iPhone 7).

## Features

- **Linear Switcher:** cards sit side by side instead of stacked
- **SBCard:** your Home Screen as a card to the right of the newest app. It comes first when you open the switcher from the Home Screen. Tap it to go Home, swipe it up to close all apps
- **Multi-Side:** your real Control Center modules under the cards, scrolling vertically in pages
- **Headers:** app icon and name below each card
- **Quick Actions:** Play, Close All, Respring, Unlock All, Control Center and Low Power Mode, revealed by pulling the last card on the right to the left. The one next to your finger turns red and runs when you let go
- **Wallpaper Only:** no blur and no Home Screen icons behind the cards
- **App Lock:** swipe down on a card to protect it from being closed

Not included: Grid Switcher, Side-by-Side, horizontal Control Center scrolling, Cleared Apps, Open to current, Hide dock.

## Requirements

iOS 15.0 to 15.8.x, a rootless jailbreak, ElleKit and PreferenceLoader. The prebuilt package is `arm64` (A8 to A11). A12 and newer need an `arm64e` build, see below.

## Build

Install [Theos](https://theos.dev) with the iOS 15.6 SDK, then:

```sh
make test                                # layout checks, runs on any computer
make package FINALPACKAGE=1              # A8 to A11
make package FINALPACKAGE=1 ARCHS="arm64 arm64e"   # adds A12 and newer, needs a Mac with Xcode
```

## How it works

| File | Job |
|---|---|
| `Tweak/GSTLayout.h` | All sizes and positions, in plain C with tests |
| `Tweak/Tweak.m` | Hooks: switcher layout, headers, App Lock, opening and closing |
| `Tweak/GSTOverlay.m` | Window above the switcher that hosts the Control Center modules |
| `Tweak/GSTQuickActions.m` | The Quick Actions buttons |
| `Tweak/GSTHomeCard.m` | The Home Screen card |
| `Tweak/GSTSupport.m` | Settings, log, and guarded access to private API |
| `Prefs/` | Settings pane |

- iOS already contains a grid switcher. AppSwitcherPro asks for that style and answers its layout questions with one row, so opening, closing and snapshots stay Apple's.
- iOS keeps one shared grid of Control Center modules and moves it between hosts. AppSwitcherPro borrows it while the switcher is open and Control Center takes it back.
- Every hook is checked against the running iOS first. If a method is missing or has another signature, that hook is skipped and logged.

## Troubleshooting

Open the app switcher once, then use **Settings > AppSwitcherPro > Share Diagnostics** and attach the file to an issue. It is the tweak's log and can contain app identifiers. The method names of the iOS classes involved are in `/var/mobile/Library/Logs/AppSwitcherPro/classes.txt`.

If SpringBoard crashes three times right after starting, AppSwitcherPro sits out the next start.

## Credits

- **[Gabriele Filipponi](https://twitter.com/gabrielefilipp5)**, developer of the original [Gesto](https://repo.dynastic.co/gesto)
- **[Alessandro Chiarlitti](https://twitter.com/aesign_)**, designer of the original Gesto
- **[Julio Verne](https://twitter.com/ijulioverne)**, creator of SBCard, the idea behind the Home Screen card. The code here is new
- **0utlier**, AppSwitcherPro

AppSwitcherPro, called Gesto15 until beta 9, is an independent rebuild. It contains no code or artwork from Gesto and is not affiliated with its creators.

## License

MIT
