import ProjectDescription

// OpenPride iOS: native SwiftUI client for https://openpride.run.
// Generate with `tuist generate`. `project.yml` is the XcodeGen mirror used on build
// hosts without Tuist; keep both in sync.

let bundleId = "run.openpride.app"
let deploymentTarget: DeploymentTargets = .iOS("18.0")

let baseSettings: SettingsDictionary = [
    "SWIFT_VERSION": "5.0",
    "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
    "TARGETED_DEVICE_FAMILY": "1,2",
    "DEVELOPMENT_TEAM": "",
    "MARKETING_VERSION": "1.0.0",
    "CURRENT_PROJECT_VERSION": "1",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
]

let project = Project(
    name: "OpenPride",
    organizationName: "openpride",
    options: .options(developmentRegion: "pt-PT"),
    settings: .settings(
        base: baseSettings,
        configurations: [
            // OP_SHARED_KEYCHAIN_GROUP: the session is shared with the Share Extension.
            .debug(name: "Debug", settings: ["OP_ENVIRONMENT": "dev", "OP_SHARED_KEYCHAIN_GROUP": "run.openpride.shared"]),
            .release(name: "Release", settings: ["OP_ENVIRONMENT": "production", "OP_SHARED_KEYCHAIN_GROUP": "4W6N6K8TQ9.run.openpride.shared"]),
        ]
    ),
    targets: [
        .target(
            name: "OpenPride",
            destinations: [.iPhone, .iPad],
            product: .app,
            bundleId: bundleId,
            deploymentTargets: deploymentTarget,
            infoPlist: .file(path: "App/Info.plist"),
            sources: ["App/Sources/**/*.swift"],
            resources: ["App/Resources/**"],
            entitlements: .file(path: "App/OpenPride.entitlements"),
            // Explicit dependency: Tuist builds the extension first and embeds it (Embed Foundation Extensions).
            dependencies: [.target(name: "ShareExtension")],
            settings: .settings(
                base: [
                    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
                ],
                configurations: [
                    .debug(name: "Debug", settings: ["CODE_SIGN_ENTITLEMENTS": "App/OpenPride-Debug.entitlements"]),
                    .release(name: "Release", settings: [
                        "CODE_SIGN_STYLE": "Manual",
                        "DEVELOPMENT_TEAM": "4W6N6K8TQ9",
                        "CODE_SIGN_IDENTITY": "Apple Distribution",
                        "PROVISIONING_PROFILE_SPECIFIER": "GrupoOpen AppStore openpride",
                    ]),
                ]
            )
        ),
        .target(
            name: "ShareExtension",
            destinations: [.iPhone, .iPad],
            product: .appExtension,
            bundleId: "\(bundleId).ShareExtension",
            deploymentTargets: deploymentTarget,
            infoPlist: .file(path: "ShareExtension/Info.plist"),
            sources: [
                "ShareExtension/Sources/**/*.swift",
                "App/Sources/Core/KeychainStore.swift",
                "App/Sources/Core/AppEnvironment.swift",
                "App/Sources/Core/ShareCapture.swift",
                "App/Sources/Core/LinkPolicy.swift",
            ],
            resources: ["ShareExtension/Resources/**"],
            settings: .settings(
                base: ["APPLICATION_EXTENSION_API_ONLY": "YES"],
                configurations: [
                    .debug(name: "Debug", settings: ["CODE_SIGN_ENTITLEMENTS": "ShareExtension/ShareExtension.entitlements"]),
                    .release(name: "Release", settings: [
                        "CODE_SIGN_ENTITLEMENTS": "ShareExtension/ShareExtension.entitlements",
                        "SKIP_INSTALL": "YES",
                        "CODE_SIGN_STYLE": "Manual",
                        "DEVELOPMENT_TEAM": "4W6N6K8TQ9",
                        "CODE_SIGN_IDENTITY": "Apple Distribution",
                        "PROVISIONING_PROFILE_SPECIFIER": "GrupoOpen AppStore openpride share",
                    ]),
                ]
            )
        ),
        .target(
            name: "OpenPrideTests",
            destinations: [.iPhone, .iPad],
            product: .unitTests,
            bundleId: "\(bundleId).tests",
            deploymentTargets: deploymentTarget,
            infoPlist: .default,
            sources: ["App/Tests/**/*.swift"],
            resources: ["App/Tests/Fixtures/*.json"],
            dependencies: [.target(name: "OpenPride")]
        ),
        .target(
            name: "OpenPrideUITests",
            destinations: [.iPhone, .iPad],
            product: .uiTests,
            bundleId: "\(bundleId).uitests",
            deploymentTargets: deploymentTarget,
            infoPlist: .default,
            sources: ["App/UITests/**/*.swift"],
            // Sample answers for the screen pictures; they belong to the tests and never ship.
            resources: [.folderReference(path: "App/UITests/Samples")],
            dependencies: [.target(name: "OpenPride")]
        ),
    ],
    schemes: [
        .scheme(
            name: "OpenPride",
            shared: true,
            buildAction: .buildAction(targets: ["OpenPride"]),
            testAction: .targets(["OpenPrideTests", "OpenPrideUITests"]),
            runAction: .runAction(executable: "OpenPride")
        ),
    ]
)
