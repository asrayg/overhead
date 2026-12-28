# Overhead

A native macOS app that shows the aircraft flying above you right now: in a window, in the menu bar, in desktop widgets, and as a live wallpaper behind your icons.

Made for Anvay, from Asray.

Requires macOS 14 or newer, on Apple Silicon or Intel. No accounts, keys, subscriptions or third-party packages.

## Install

1. Open `Overhead.dmg` and drag **Overhead** to **Applications**.
2. Open it. Copies that haven't been notarized by Apple are blocked the first time:
   open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.
   The Terminal equivalent is `xattr -dr com.apple.quarantine /Applications/Overhead.app`.
3. Allow location access when asked, or choose a place by hand.
4. For widgets, Control-click the desktop, choose **Edit Widgets**, and search for Overhead.

## Build

You need Xcode 15.2 or newer.

```sh
scripts/build.sh      # dist/Overhead.app, universal Release build
scripts/package.sh    # dist/Overhead.dmg
scripts/install.sh    # copy to /Applications and open
scripts/test.sh       # unit tests
```

`Overhead.xcodeproj` is checked in, so you can also open it and press Run. It is generated from `project.yml`; if you add files, run `xcodegen generate`.

### Signing

Without setup, builds are ad hoc signed. For an app you're giving to someone, signing with an Apple team is better: macOS 15 and later may otherwise ask for permission before the widgets can read the app's data, and ask for location access again after each update.

```sh
cp Config/Local.example.xcconfig Config/Local.xcconfig   # git-ignored
```

Put your team ID in both places in that file, then build.

| Signing | Cost | On another Mac |
| --- | --- | --- |
| Ad hoc (default) | Free | Needs Open Anyway. Widgets may ask for data access or stay empty on macOS 15+. |
| Apple Development, free Apple ID | Free | Only suited to Macs registered to your team. Simplest is to build on the recipient's Mac. |
| Developer ID, notarized | Apple Developer Program | Opens normally. |

For Developer ID, set `CODE_SIGN_STYLE = Manual` and `CODE_SIGN_IDENTITY = Developer ID Application` in `Local.xcconfig`, save credentials once with `xcrun notarytool store-credentials overhead`, then:

```sh
scripts/build.sh && NOTARY_PROFILE=overhead scripts/package.sh
```

## Where the data comes from

| Data | Provider | Limits and terms (checked December 2026) |
| --- | --- | --- |
| Positions | [adsb.fi](https://adsb.fi) | 1 request/second. Personal, non-commercial use, with a citation and link. |
| Positions, fallback | [adsb.lol](https://www.adsb.lol) | 500 requests/day without a key; Overhead stops at 400. ODbL 1.0. |
| Routes | [VRS standing data](https://github.com/vradarserver/standing-data), served by adsb.lol | CC0. Bursts are throttled, so lookups are spaced out and cached for a day. |
| Airlines | VRS standing data, bundled | CC0 |
| Airports | [OurAirports](https://ourairports.com/data/), bundled | Public domain |
| Maps | Apple MapKit | |

adsb.lol is second because its keyless allowance would run out in under three hours at this refresh rate. Positions refresh every 18 seconds, or every 30 when saving power.

**Routes are checked before they're shown.** ADS-B doesn't broadcast origin or destination, and callsign databases are sometimes wrong. A route appears only if the aircraft is near the path between the two airports and heading the right way. Otherwise the app says the route isn't available. Progress is calculated from the same verified route.

**Privacy.** Your location is rounded to two decimal places, about a kilometre, before it's sent to a flight data provider. Apple's map and place-name services receive the location they need to work.

## Things to know

- **Wallpaper.** It's a click-through window at macOS's desktop level, above your normal wallpaper and below icons and apps. Your own wallpaper is never changed. It pauses when covered, asleep or locked, and slows down on battery.
- **Widgets.** macOS decides when widgets refresh, typically every 15 minutes or more. They show the time of their data and switch to "Last seen" when it is old. If the app isn't running, the widget fetches positions itself.
- **Demonstration mode.** In Settings. Its aircraft and airlines are invented, and it's labelled everywhere it appears.
- **The dedication.** Open About Overhead and click the icon.
- Not for navigation.

## Code map

```
Shared/            compiled into both the app and the widget
  Models/          aircraft, routes and route checks, settings, units
  Networking/      feed parser, providers and fallback, routes, demo traffic
  Selection/       which aircraft matter, and which is featured
  Reference/       airlines, airports, aircraft types
  Cache/           App Group snapshot for widgets
  Map/  Theme/  Widgets/
App/
  Core/            tracker, location, power, settings
  Wallpaper/  MenuBar/  Main/  Onboarding/  Settings/
Widget/            WidgetKit timeline
Tests/             parsing (recorded responses), selection, routes, limits, units
```

`Overhead --render <folder>` in a Debug build draws every screen to PNG with sample data. The app is sandboxed, so use a folder inside `~/Library/Containers/com.asrayg.overhead/Data/tmp`.

To refresh the bundled tables, run `scripts/make_reference_data.py`. To redraw the icon, run `scripts/make_icon.swift`.
