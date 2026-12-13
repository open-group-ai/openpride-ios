import SwiftUI
import UIKit

/// OpenPride design tokens. Spacing, radii, type scale and component quality follow
/// OpenHome (`openhome-ios/ios/App/Sources/Design/Theme.swift`); the palette is OpenPride's own:
/// OpenHome neutrals plus a violet accent (AA with white text) and a subtle pride-spectrum bar.
enum OP {
    enum C {
        static let ink = Color(light: 0x0A0A0A, dark: 0xF5F5F5)
        static let sub = Color(light: 0x56616C, dark: 0xB4BCC4)
        static let bg = Color(light: 0xFFFFFF, dark: 0x0A0A0A)
        static let bg2 = Color(light: 0xF6F6F6, dark: 0x161616)
        static let bg3 = Color(light: 0xEDEDED, dark: 0x222222)
        static let card = Color(light: 0xFFFFFF, dark: 0x1A1A1A)
        static let line = Color(light: 0xE8EBEE, dark: 0x2A2D30)
        /// OpenPride violet `#6D28D9` (7.1:1 on white). Dark mode uses a light violet with ink text.
        static let accent = Color(light: 0x6D28D9, dark: 0xB39BFB)
        static let accentSoft = Color(light: 0xF1EAFE, dark: 0x2A1E47)
        static let onAccent = Color(light: 0xFFFFFF, dark: 0x0A0A0A)
        static let onInk = Color(light: 0xFFFFFF, dark: 0x0A0A0A)
        static let green = Color(light: 0x0A7A36, dark: 0x3DDC84)
        static let red = Color(light: 0xC81E1E, dark: 0xFF6B57)
        static let amber = Color(light: 0x8A5A00, dark: 0xF5C04A)
        static let amberSoft = Color(light: 0xFFF4D6, dark: 0x3A2E0A)
        static let blue = Color(light: 0x1F5FD0, dark: 0x6EA8FF)

        /// Six-stripe pride spectrum, used only as a thin brand accent.
        static let spectrum: [Color] = [
            Color(hex: 0xE40303), Color(hex: 0xFF8C00), Color(hex: 0xFFED00),
            Color(hex: 0x008026), Color(hex: 0x24408E), Color(hex: 0x732982),
        ]
    }

    enum R {
        static let sm: CGFloat = 12
        static let md: CGFloat = 14
        static let lg: CGFloat = 18
        static let xl: CGFloat = 24
    }

    enum S {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 20
        static let xl: CGFloat = 28
        static let xxl: CGFloat = 40
        static let gutter: CGFloat = 16
        static let touch: CGFloat = 44
    }

    enum F {
        static let hero = FontStyle.font(.extraBold, size: 30, relativeTo: .largeTitle)
        static let h1 = FontStyle.font(.extraBold, size: 26, relativeTo: .title)
        static let h2 = FontStyle.font(.extraBold, size: 22, relativeTo: .title2)
        static let h3 = FontStyle.font(.bold, size: 18, relativeTo: .title3)
        static let headline = FontStyle.font(.bold, size: 16, relativeTo: .headline)
        static let body = FontStyle.font(.medium, size: 16, relativeTo: .body)
        static let bodyBold = FontStyle.font(.bold, size: 16, relativeTo: .body)
        static let sub = FontStyle.font(.medium, size: 14, relativeTo: .subheadline)
        static let subBold = FontStyle.font(.bold, size: 14, relativeTo: .subheadline)
        static let caption = FontStyle.font(.medium, size: 12, relativeTo: .caption)
        static let captionBold = FontStyle.font(.bold, size: 12, relativeTo: .caption)
        static let button = FontStyle.font(.bold, size: 16, relativeTo: .body)
    }

    static func shadow<V: View>(_ v: V) -> some View {
        v.shadow(color: Color.black.opacity(0.04), radius: 1, y: 1)
         .shadow(color: Color.black.opacity(0.06), radius: 12, y: 6)
    }
}

enum FontStyle {
    enum Weight: String, CaseIterable {
        case regular = "PlusJakartaSans-Regular"
        case medium = "PlusJakartaSans-Medium"
        case semiBold = "PlusJakartaSans-SemiBold"
        case bold = "PlusJakartaSans-Bold"
        case extraBold = "PlusJakartaSans-ExtraBold"
    }

    static func font(_ weight: Weight, size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    static func uiFont(_ weight: Weight, size: CGFloat) -> UIFont {
        UIFont(name: weight.rawValue, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }

    static func register() {
        for weight in Weight.allCases {
            guard UIFont(name: weight.rawValue, size: 12) == nil,
                  let url = Bundle.main.url(forResource: weight.rawValue, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    @MainActor static func applyAppearance() {
        let ink = UIColor(OP.C.ink)
        let nav = UINavigationBarAppearance()
        nav.configureWithDefaultBackground()
        nav.backgroundColor = UIColor(OP.C.bg).withAlphaComponent(0.94)
        nav.shadowColor = UIColor(OP.C.line)
        nav.titleTextAttributes = [.font: uiFont(.bold, size: 17), .foregroundColor: ink]
        nav.largeTitleTextAttributes = [.font: uiFont(.extraBold, size: 32), .foregroundColor: ink]
        UINavigationBar.appearance().standardAppearance = nav
        // At the scroll edge the bar is transparent so the large title is not drawn under the
        // translucent bar fill (on newer iOS that washed the large title out to light grey).
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        edge.titleTextAttributes = nav.titleTextAttributes
        edge.largeTitleTextAttributes = nav.largeTitleTextAttributes
        UINavigationBar.appearance().scrollEdgeAppearance = edge
        UINavigationBar.appearance().compactAppearance = nav

        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundColor = UIColor(OP.C.bg).withAlphaComponent(0.96)
        let item = UITabBarItemAppearance()
        item.normal.titleTextAttributes = [.font: uiFont(.semiBold, size: 11), .foregroundColor: UIColor(OP.C.sub)]
        item.normal.iconColor = UIColor(OP.C.sub)
        item.selected.titleTextAttributes = [.font: uiFont(.bold, size: 11), .foregroundColor: UIColor(OP.C.accent)]
        item.selected.iconColor = UIColor(OP.C.accent)
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self = Color(UIColor { traits in UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light) })
    }
    init(hex: UInt32) { self = Color(UIColor(hex: hex)) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
