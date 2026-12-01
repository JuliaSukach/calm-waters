# Calm Waters for iPhone

The Calm Waters web app (`../index.html`) wrapped in an Expo app, plus a home-screen widget that shows your binge-free days and a little aquarium or forest.

## What you get

- **The app:** the same Calm Waters you use on the web, full screen. Your data is saved on the phone.
- **Home-screen widget:**
  - small: day count over your aquarium or forest
  - medium: day count, fish or tree count, the scene, and an **I have an urge** button that opens straight into urge mode
- **Lock-screen widgets:** the day count.

The widget updates whenever you change something in the app, and again at midnight on its own.

## You need

- A Mac with **Xcode 26** (tested setup: Xcode 26.2; Expo SDK 55), plus its command line tools
- **CocoaPods 1.16.2+** (`brew install cocoapods`)
- **Node 20+**
- An Apple ID. With a free account the app must be reinstalled from Xcode every 7 days. A paid Apple Developer account removes that limit and lets you use TestFlight.

## Run it on your iPhone

```bash
cd mobile
npm install
```

1. Find your Team ID in Xcode under Settings → Accounts, or at developer.apple.com → Membership. Add it to `app.json` under `expo.ios`:
   `"appleTeamId": "ABCDE12345"`
2. If someone else already uses the bundle ID `com.juliasukach.calmwaters`, change it and the App Group (`group.com.juliasukach.calmwaters`) in `app.json`, `src/widgetData.ts` and `targets/widget/CalmWatersWidget.swift`.
3. Plug in your iPhone (with Developer Mode on: Settings → Privacy & Security), then:

```bash
npm run prebuild      # copies the web app in and generates the Xcode project, including the widget
npx expo run:ios --device
```

4. On the phone, long-press the home screen → **+** → search for **Calm Waters** → add the small or medium widget.

If signing fails, open `ios/CalmWaters.xcworkspace` in Xcode. For both the **CalmWaters** and **CalmWatersWidget** targets, pick your team under Signing & Capabilities, then press Run.

### Without a Mac build: EAS

```bash
npx eas-cli@latest build -p ios --profile development
```

EAS takes care of signing, including the widget's App Group. This needs a paid Apple Developer account.

## Changing the app

The UI lives in `../index.html`, which is the same file Vercel serves. `npm run start`, `npm run ios` and `npm run prebuild` copy it into `src/webHtml.ts` automatically. The widget is SwiftUI in `targets/widget/`. After editing anything there or in `app.json`, run `npm run prebuild` again.
