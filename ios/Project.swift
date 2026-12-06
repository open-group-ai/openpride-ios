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
            .debug(name: "Debug", settings: ["OP_ENVIRONMENT": "dev"]),
            .release(name: "Release", settings: ["OP_ENVIRONMENT": "production"]),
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
            settings: .settings(
                base: [
                    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
                ],
                configurations: [
                    .debug(name: "Debug"),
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
