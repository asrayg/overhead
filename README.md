# Overhead

A native macOS app that shows the aircraft flying above you right now: in a window, in the menu bar, in desktop widgets, and as a live wallpaper behind your icons.

Made for Anvay, from Asray.

Requires macOS 14 or newer, on Apple Silicon or Intel. No accounts, keys, subscriptions or third-party packages.

## What it does

- **Click any aircraft** for its photo, verified route and arrival estimate, where to look in the sky, altitude and speed history, autopilot settings, wind and temperature outside, squawk, age and registration.
- **Explore the map.** Drag, pinch or scroll anywhere in the world, colour aircraft by altitude, and click an airport for its runways, live weather and which runway the wind favours.
- **Search** by flight, registration, airport, transponder address or squawk, and list military aircraft in the air now.
- **Logbook** of every aircraft, type and airline that has passed over, with records.
- **Alerts** for emergencies, military aircraft, types you haven't seen before, and aircraft you're watching.
- **Units** in miles, kilometres, or the knots and nautical miles pilots use.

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

### App Store

`scripts/appstore.sh` archives and signs for the Mac App Store, and `--upload` sends the build. It needs **Xcode 16 or newer**: older versions leave app groups out of Mac store profiles, and the export fails. On Xcode 15, run `scripts/appstore.sh --archive-only`, then `scripts/sign-appstore.sh`, and upload `build/Overhead.pkg` with `xcrun altool --upload-app`.

## Where the data comes from

| Data | Provider | Limits and terms (checked December 2026) |
| --- | --- | --- |
| Positions | [adsb.fi](https://adsb.fi) | 1 request/second. Personal, non-commercial use, with a citation and link. |
| Positions, fallback | [adsb.lol](https://www.adsb.lol) | 500 requests/day without a key; Overhead stops at 400. ODbL 1.0. |
| Routes | [VRS standing data](https://github.com/vradarserver/standing-data), served by adsb.lol | CC0. Bursts are throttled, so lookups are spaced out and cached for a day. |
| Airlines | VRS standing data, bundled | CC0 |
| Airports | [OurAirports](https://ourairports.com/data/), bundled | Public domain |
| Flight history | adsb.lol | Shares the 400/day allowance above. |
| Photos | [airport-data.com](https://airport-data.com) | Shown with the photographer's name. |
| Airport weather | [Aviation Weather Center](https://aviationweather.gov) | 100 requests/minute. US government. |
| Runways | OurAirports, bundled | Public domain |
| Aircraft types | VRS standing data, bundled | CC0 |
| Maps | Apple MapKit | |

adsb.lol is second because its keyless allowance would run out in under three hours at this refresh rate. Positions refresh every 18 seconds, or every 30 when saving power.

**The App Store copy uses only adsb.lol.** adsb.fi's terms are for personal use, and airport-data.com doesn't say that apps may embed its photos, so `scripts/appstore.sh` builds with `OVERHEAD_FLAGS=OPEN_DATA`, which leaves both out and links to photos instead. To stay within 500 requests a day it refreshes every 30 seconds while you use it and every 5 to 11 minutes in the background.

**Routes are checked before they're shown.** ADS-B doesn't broadcast origin or destination, and callsign databases are sometimes wrong. A route appears only if the aircraft is near the path between the two airports and heading the right way. Otherwise the app says the route isn't available. Progress is calculated from the same verified route.

**Owners.** Registered owners are shown only when they are organisations, never private people.

**Privacy.** Your location is rounded to two decimal places, about a kilometre, before it's sent to a flight data provider. Opening a flight or airport sends its identifier to the photo, history or weather provider. The logbook stays on your Mac. Apple's map and place-name services receive the location they need to work.

## Things to know

- **Wallpaper.** It's a click-through window at macOS's desktop level, above your normal wallpaper and below icons and apps. Your own wallpaper is never changed. It pauses when covered, asleep or locked, and slows down on battery.
- **Widgets.** macOS decides when widgets refresh, typically every 15 minutes or more. They show the time of their data and switch to "Last seen" when it is old. If the app isn't running, the widget fetches positions itself.
- **Demonstration mode.** In Settings. Its aircraft and airlines are invented, and it's labelled everywhere it appears.
- **The dedication.** Open About Overhead and click the icon.
- **Arrival times** are estimates from distance and current speed, not airline schedules.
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
  Core/            tracker, location, power, settings, explorer, logbook, alerts
  Wallpaper/  MenuBar/  Main/  Onboarding/  Settings/
Widget/            WidgetKit timeline
Tests/             parsing (recorded responses), selection, routes, limits, units
```

`Overhead --render <folder>` in a Debug build draws every screen to PNG with sample data. Add `--live` for real traffic, `--store` for App Store sizes, or `--only main,detail` for some screens. The app is sandboxed, so use a folder inside `~/Library/Containers/com.asrayg.overhead/Data/tmp`.

To refresh the bundled tables, run `scripts/make_reference_data.py`. To redraw the icon, run `scripts/make_icon.swift`.
