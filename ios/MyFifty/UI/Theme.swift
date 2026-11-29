import SwiftUI
import MyFiftyCore

extension Color {
    static let appBackground = Color("Background")
    static let surface = Color("Surface")
    static let surfaceHigh = Color("SurfaceHigh")
    static let primaryContainer = Color("PrimaryContainer")
    static let onPrimaryContainer = Color("OnPrimaryContainer")
    static let goldContainer = Color("GoldContainer")
    static let onGoldContainer = Color("OnGoldContainer")
    static let positive = Color("Positive")
    static let negative = Color("Negative")
    static let track = Color("Track")

    init(hex: String) {
        let c = MyFiftyCore.Category(key: "", name: "", color: hex).rgb
        self.init(red: c.red, green: c.green, blue: c.blue)
    }
}

func balanceColor(_ cents: Int64) -> Color {
    cents > 0 ? .positive : cents < 0 ? .negative : .secondary
}

/// Icone disponibili per le categorie: chiave salvata su Supabase → SF Symbol (stesse chiavi di Android).
enum CategoryIcons {
    static let all: [(key: String, symbol: String)] = [
        ("cart", "cart"), ("bolt", "bolt"), ("fire", "flame"), ("water", "drop"), ("wifi", "wifi"),
        ("tv", "play.tv"), ("house", "house"), ("building", "building.2"), ("cleaning", "bubbles.and.sparkles"),
        ("build", "wrench.and.screwdriver"), ("restaurant", "fork.knife"), ("car", "car"), ("pets", "pawprint"),
        ("health", "cross.case"), ("gift", "gift"), ("sport", "dumbbell"), ("travel", "airplane"),
        ("baby", "stroller"), ("school", "graduationcap"), ("phone", "iphone"), ("drink", "wineglass"),
        ("plant", "leaf"), ("laundry", "washer"), ("tag", "tag"), ("more", "ellipsis"),
    ]
    static func symbol(_ key: String) -> String { all.first { $0.key == key }?.symbol ?? "tag" }
}

extension MyFiftyCore.Category {
    var uiColor: Color { let c = rgb; return Color(red: c.red, green: c.green, blue: c.blue) }
    var symbol: String { CategoryIcons.symbol(icon) }
}

struct LogoView: View {
    var size: CGFloat
    var body: some View {
        Image("Logo").resizable().scaledToFit().frame(width: size, height: size).clipShape(Circle())
            .accessibilityLabel("myFifty")
    }
}

struct CategoryBadge: View {
    let category: MyFiftyCore.Category
    var size: CGFloat = 40
    var symbol: String? = nil
    var body: some View {
        ZStack {
            Circle().fill(category.uiColor.opacity(0.18))
            Image(systemName: symbol ?? category.symbol)
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(category.uiColor)
        }
        .frame(width: size, height: size)
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 36
    var body: some View {
        ZStack {
            Circle().fill(Color.primaryContainer)
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased().isEmpty ? "?" :
                    String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Color.onPrimaryContainer)
        }
        .frame(width: size, height: size)
    }
}

/// Riquadro con sfondo arrotondato (equivalente delle card Android).
struct CardView<Content: View>: View {
    var title: String? = nil
    var background: Color = .surface
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var color: Color = .primary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct EmptyStateView: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(spacing: 10) {
            LogoView(size: 96)
            Text(title).font(.headline).multilineTextAlignment(.center)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

/// Barra orizzontale proporzionale.
struct HBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.track)
                Capsule().fill(color).frame(width: max(0, min(1, fraction)) * g.size.width)
            }
        }
        .frame(height: 8)
    }
}

/// "Chip" selezionabile (come i FilterChip di Material).
struct Chip: View {
    let label: String
    var symbol: String? = nil
    var tint: Color = .accentColor
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                else if let symbol { Image(systemName: symbol).foregroundStyle(tint) }
                Text(label).lineLimit(1)
            }
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(selected ? Color.goldContainer : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.secondary.opacity(0.35)))
            .foregroundStyle(selected ? Color.onGoldContainer : Color.primary)
            .fixedSize()
        }
        .buttonStyle(.plain)
    }
}

/// Disposizione "a capo" (come FlowRow di Compose).
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}
