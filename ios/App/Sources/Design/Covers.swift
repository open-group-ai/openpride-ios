import SwiftUI

/// The pictures that ship with the app. All three are CC0, so no credit is shown. Licence record (Wikimedia Commons):
/// photo_pride: Christopher_Street_Day_Berlin_2019_144.jpg, cropped so nobody in front is recognisable. Keep it that way.
/// photo_lisboa: Panorama_Lisabona_27.8.2024.jpg. photo_porto: Porto_Cityscapes_-_PortoCityscapes5671.jpg.
enum Photo: String {
    case pride = "photo_pride", lisboa = "photo_lisboa", porto = "photo_porto"

    static func city(_ name: String?) -> Photo? {
        switch name?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "lisboa", "lisbon": .lisboa
        case "porto", "oporto": .porto
        default: nil
        }
    }
}

/// A photo that fills whatever height its content or frame needs, darker at the bottom so white words stay readable.
/// The photo is decorative; the words carry the meaning.
struct PhotoPanel<Content: View>: View {
    let photo: Photo
    var minHeight: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: OP.S.xxs) { content() }
            .padding(OP.S.l)
            .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .bottomLeading)
            .foregroundStyle(.white)
            .background {
                LinearGradient(stops: [.init(color: .black.opacity(0.05), location: 0), .init(color: .black.opacity(0.35), location: 0.45),
                                       .init(color: .black.opacity(0.82), location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .background {
                Color(hex: 0x16181D).overlay { Image(photo.rawValue).resizable().scaledToFill() }.clipped().accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: OP.R.xl))
    }
}

/// Picture of an event: its own image, or a calm two-colour cover with one familiar symbol per category (as on the web).
struct EventCover: View {
    let event: Event
    /// Small thumbnails show the symbol alone.
    var small = false

    var body: some View {
        Color.clear
            .overlay {
                if let url = event.imageUrl.flatMap(URL.init(string:)) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { art }
                    }
                } else { art }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private var art: some View {
        let look = Self.look(event.category)
        return LinearGradient(colors: [Color(hex: look.from), Color(hex: look.to)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: small ? .center : .bottomTrailing) {
                Image(systemName: look.symbol)
                    .font(.system(size: small ? 28 : 120, weight: small ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(small ? 0.95 : 0.24))
                    .offset(x: small ? 0 : 18, y: small ? 0 : 22)
            }
    }

    static func look(_ category: String?) -> (from: UInt32, to: UInt32, symbol: String) {
        switch category {
        case "pride": (0xE40303, 0x732982, "flag.fill")
        case "party": (0x7C3AED, 0xDB2777, "music.note")
        case "culture": (0x1D4ED8, 0x7C3AED, "theatermasks.fill")
        case "arts": (0xC2410C, 0xBE185D, "paintpalette.fill")
        case "sports": (0x047857, 0x0E7490, "figure.run")
        case "workshop": (0xB45309, 0xC2410C, "hammer.fill")
        case "volunteering": (0x0F766E, 0x15803D, "hands.sparkles.fill")
        case "family": (0xDB2777, 0xF59E0B, "figure.2.and.child.holdinghands")
        case "wellbeing": (0x0E7490, 0x4F46E5, "heart.fill")
        case "education": (0x1E40AF, 0x0F766E, "book.fill")
        case "activism": (0xB91C1C, 0x7C2D12, "megaphone.fill")
        default: (0x6D28D9, 0x2563EB, "person.2.fill")
        }
    }
}

/// Month and day like a page of a calendar. The full date is read out with the event, so this stays silent.
struct DayTile: View {
    let date: Date?
    var tz: String?

    var body: some View {
        VStack(spacing: 0) {
            Text(part(.dateTime.month(.abbreviated)).replacingOccurrences(of: ".", with: "").uppercased())
                .font(OP.F.captionBold).foregroundStyle(OP.C.accent)
            Text(part(.dateTime.day())).font(OP.F.h2).foregroundStyle(OP.C.ink)
        }
        .lineLimit(1)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, OP.S.s).padding(.vertical, 6)
        .frame(minWidth: 54)
        .background(OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.sm))
        .accessibilityHidden(true)
    }

    private func part(_ style: Date.FormatStyle) -> String {
        guard let date else { return "" }
        var style = style
        if let tz, let zone = TimeZone(identifier: tz) { style.timeZone = zone }
        return date.formatted(style)
    }
}

/// A person or group without a picture: initials on a colour that stays the same for the same name.
struct InitialsAvatar: View {
    let name: String
    var size: CGFloat = 40

    var body: some View {
        Circle().fill(LinearGradient(colors: Self.colors(name).map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                Text(Self.initials(name)).font(.custom(FontStyle.Weight.bold.rawValue, fixedSize: size * 0.38)).foregroundStyle(.white)
            }
            .accessibilityHidden(true)
    }

    static func initials(_ name: String) -> String {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return words.prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }

    /// Dark enough for white letters on either end.
    private static let palette: [[UInt32]] = [[0x6D28D9, 0x2563EB], [0xBE185D, 0x7C3AED], [0x0F766E, 0x1D4ED8],
                                              [0xB45309, 0xBE185D], [0x047857, 0x0E7490], [0xB91C1C, 0x732982]]
    private static func colors(_ name: String) -> [UInt32] {
        palette[name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF } % palette.count]
    }
}

/// A square-ish choice: symbol above one short label.
struct ActionTile: View {
    let title: String
    let symbol: String
    var on = false

    var body: some View {
        VStack(spacing: OP.S.xs) {
            Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(OP.C.accent)
                .symbolEffect(.bounce, value: on)
                .accessibilityHidden(true)
            Text(title).font(OP.F.subBold).foregroundStyle(OP.C.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, OP.S.xs).padding(.vertical, OP.S.s)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity)
        .background(on ? OP.C.accentSoft : OP.C.card, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .overlay(RoundedRectangle(cornerRadius: OP.R.lg).stroke(on ? OP.C.accent : OP.C.line))
        .contentShape(RoundedRectangle(cornerRadius: OP.R.lg))
    }
}

/// Tiles side by side; one below the other at accessibility text sizes.
struct TileRow<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: OP.S.xs)) : AnyLayout(HStackLayout(spacing: OP.S.xs))
        // As tall as the tallest tile, so a title on two lines does not make the row uneven.
        layout { content() }.buttonStyle(.opPress).fixedSize(horizontal: false, vertical: true)
    }
}

/// Cards and tiles give way a little under the finger.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PressStyle { static var opPress: PressStyle { .init() } }

/// Chips that wrap onto as many lines as they need.
struct Flow: Layout {
    var spacing: CGFloat = OP.S.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = place(subviews, in: width)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, in: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ views: Subviews, in width: CGFloat) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in views {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x - spacing)
        }
        return (frames, widest, y + line)
    }
}

/// One plain fact with its symbol.
struct FactChip: View {
    let text: String
    let symbol: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).imageScale(.small).foregroundStyle(OP.C.accent).accessibilityHidden(true)
            Text(text).foregroundStyle(OP.C.ink).fixedSize(horizontal: false, vertical: true)
        }
        .font(OP.F.sub)
        .padding(.horizontal, OP.S.s).padding(.vertical, OP.S.xs)
        .background(OP.C.bg2, in: RoundedRectangle(cornerRadius: OP.R.lg))
        .accessibilityElement(children: .combine)
    }
}
