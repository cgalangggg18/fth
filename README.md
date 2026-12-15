# Farm-to-Home (FTH)

A Flutter mobile app that connects Filipino farmers with bulk buyers and
logistics companies. Farmers list their crops, buyers order them (also before
harvest, as a pre-order), and the app follows each order until delivery.

The Dart package name is `farmm`.

## Who uses the app

| Role | What they do | Screen colours |
| --- | --- | --- |
| Farmer | Adds crops and growth-stage photos, sets prices, accepts orders, tracks expenses and sales | Green |
| Bulk buyer | Browses crops, pre-orders or buys, tracks orders, messages farmers | Orange |
| Logistics | Signs up as a company or an individual driver | Blue |

The app has three languages (English, Filipino, Kapampangan) and a text-size
setting. Both are in **Settings & Accessibility** and are remembered on the
phone.

## Run the app

You need Flutter 3.41.7 (Dart 3.11).

```
flutter pub get
flutter run
```

## Backend

- The app talks to a Django REST backend at
  `https://fth-backend-f4y4.onrender.com`. The address is set in
  `lib/services/api_constants.dart`.
- The backend source code is in a separate repository, not in this one.
- The server is on a free plan and goes to sleep. The first request after a
  quiet period can take 30 to 60 seconds. This is normal: wait, then try again.

### Reading API responses while developing

Debug builds print API responses with `debugPrint`. With an emulator or a
phone connected:

```
adb logcat -s flutter
```

Release builds print nothing, so names, phone numbers and addresses never
reach the phone's log.

## Tests and checks

```
flutter analyze
flutter test
```

- Tests never call the real server. They fake HTTP with `http.runWithClient`
  and `MockClient`.
- GitHub runs both commands on every push and pull request
  (`.github/workflows/ci.yml`).

## Folder map

```
lib/
  main.dart              App start: providers, language, text size, error safety net
  localization/          Text in English, Filipino and Kapampangan
  models/                Plain data classes (orders, listings, sign-up forms)
  providers/             App state (language, settings, cart, orders, sign-up forms)
  services/              All calls to the backend (login, crops, orders, chat)
  utils/                 Small helpers (crop growth, delivery dates, number input)
  widgets/               Widgets shared by several screens (help sheet, chat, back guards)
  screens/
    language_selection_screen.dart, user_type_selection_screen.dart,
    authentication_screen.dart      First screens: language, role, login
    farmer_signup/                  Farmer sign-up steps
    buyer_register_screen.dart      Bulk buyer sign-up (4 steps on one screen)
    bulk_buyer_signup/              Buyer mailed-code screen
    logistics_signup/               Logistics sign-up steps
    farmer_dashboard/               Farmer home, crops, orders, expenses, sales report, profile
    buyer_dashboard/                Buyer marketplace, cart, orders, farmers, messages
    settings_screen.dart            Language and text size
    notifications_screen.dart       Notification list
assets/data/region3_pins.json       One map point per Region III barangay (sign-up address)
tool/build_region3_pins.py          Script that builds the file above
test/                               Unit and widget tests
```

## Things to know

- **Sign-up needs a mailed code.** After sign-up the FTH team checks the
  documents and mails a verification code to the address given.
- **Document photos are private.** The ID and selfie taken at sign-up are for
  verification only and are never shown to buyers.
- **Known backend gap:** the buyer listings feed does not yet send the
  farmer's name, location and harvest dates for every listing, so the app
  fills them in from other requests where it can.
- **No secrets in this repository.** Do not commit passwords, tokens or
  signing keys.
