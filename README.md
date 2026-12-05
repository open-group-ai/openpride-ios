# OpenPride for iOS

Native SwiftUI application for https://openpride.run.

The iOS app is a first-class native client for the OpenPride product and backend. It must not be a WebView wrapper. It shares the OpenPride brand, API contracts, accounts, permissions and feature semantics with the web application.

## Design reference

Use OpenHome as the official Open Group design-system reference:
- Web: https://github.com/open-group-ai/openhome
- Native iOS: https://github.com/open-group-ai/openhome-ios
- Native design architecture: https://github.com/open-group-ai/openhome-ios/blob/develop/ios/ARCHITECTURE.md

Keep a distinct OpenPride palette and brand while following the OpenHome standards for typography, spacing, components, accessibility, light-first design and interaction quality.

## Release

- `develop` is the integration branch.
- `main` is the release branch.
- Builds and App Store submissions must follow the current Open Group iOS release workflow and authorized submission process.

## Build

```sh
cd ios
xcodegen generate            # project.yml → OpenPride.xcodeproj (Project.swift is the Tuist equivalent)
xcodebuild -scheme OpenPride -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build test
```

- Bundle id `run.openpride.app`, team `4W6N6K8TQ9`, iOS 18+, iPhone and iPad.
- Debug uses `https://dev.openpride.run`; Release uses `https://openpride.run` (`OP_ENVIRONMENT`).
- Strings live in `ios/App/Resources/Localizable.xcstrings` (pt-PT source, en, es).
- `ios/scripts/archive.sh` makes a signed Release archive. It needs the App Store provisioning profile for `run.openpride.app`.
- Deep links: `https://openpride.run/{events,groups,news,organizations}/<slug>`, `/concierge`, `/resources`, and the `openpride://` equivalents.

## Status

SwiftUI app with five tabs (Home, Discover, Community, News, My Life), the Pride Concierge, sign-in and sign-up, and deep links. Sessions are stored in the Keychain only and wiped on sign-out.
