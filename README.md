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

## Status

Greenfield repository. Native architecture, API parity, design, test and release requirements are defined in the canonical task specification in https://github.com/open-group-ai/openpride.
