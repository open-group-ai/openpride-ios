# AGENTS.md — OpenPride iOS

Read the canonical Open Group instructions:
- https://github.com/open-group-ai/prompts/blob/main/AGENTS.md
- https://github.com/open-group-ai/prompts/blob/main/GOOGLE.md
- https://github.com/open-group-ai/prompts/blob/main/CLAUDE.md

Read the product creation specification:

## Product rules
OpenPride is a global, public, non-adult LGBTQ+ Community & Lifestyle platform. It is not a dating app and must remain isolated from adult applications and data. The native app is a first-class SwiftUI client for the same OpenPride backend and accounts.

## Native requirements
- SwiftUI; no WebView wrapper.
- Follow OpenHome's native architecture and design standards:
  https://github.com/open-group-ai/openhome-ios/blob/develop/ios/ARCHITECTURE.md
  https://github.com/open-group-ai/openhome-ios/blob/develop/ios/App/Sources/Design/Theme.swift
- Create a distinct OpenPride brand and palette, keeping OpenHome's spacing, typography, component quality, accessibility and light-first approach.
- Use Keychain for session credentials and appropriate offline storage.
- Match web API contracts, route semantics, privacy and permissions.
- Deep links must resolve to the same canonical web routes.
- Never cache private data across logout or permission revocation.
- Provide honest loading, empty, offline, denied and error states.
- Support VoiceOver, Dynamic Type, reduced motion, contrast and iPad layouts.

## Release and verification
- develop is the integration branch; main is the release branch.
- Use Mac128 as the primary iOS build host; Mac48 is overflow only under current fleet concurrency and memory rules.
- Run focused Swift tests and affected simulator journeys only.
- Do not submit through Apple unless the current authorized Open Group submission workflow permits it.
- Never claim an App Store submission or review state without evidence.

Read and record work exclusively in the [prompts repository for openpride.run](https://github.com/open-group-ai/prompts/tree/main/findings/openpride.run). Choose the matching app surface and follow the [findings lifecycle](https://github.com/open-group-ai/prompts/blob/main/findings/README.md).
