import SwiftUI

final class Hover: ObservableObject {
    @Published var on = false
}

/// Calls its builder with whether the pointer is over it.
struct Hovering<Content: View>: View {
    @StateObject private var hover = Hover()
    @ViewBuilder var content: (Bool) -> Content
    var body: some View {
        content(hover.on)
            .onHover { hover.on = $0 }
            .animation(.easeOut(duration: 0.12), value: hover.on)
    }
}

struct Panel: ViewModifier {
    var radius: CGFloat = 18
    var fill: Color = Theme.surface
    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Theme.stroke))
    }
}

extension View {
    func panel(_ radius: CGFloat = 18, fill: Color = Theme.surface) -> some View {
        modifier(Panel(radius: radius, fill: fill))
    }
}

/// Chooses between the system proxy and capturing everything.
struct ModePicker: View {
    @ObservedObject var store: Store

    var body: some View {
        HStack(spacing: 3) {
            option("Proxy", "globe", false, "Apps that follow the system proxy")
            option("TUN · whole Mac", "lock.shield", true, "All traffic. Asks for your password when connecting.")
        }
        .padding(3)
        .panel(13, fill: Theme.raised)
    }

    private func option(_ title: String, _ icon: String, _ tun: Bool, _ help: String) -> some View {
        let active = store.settings.tun == tun
        return Button {
            Task { await store.setTUN(tun) }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? Theme.mint : Theme.dim)
                .frame(maxWidth: .infinity).frame(height: 30)
                .background(active ? Theme.mint.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .disabled(store.status == .connecting)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct OutboundTag: View {
    let outbound: String
    var body: some View {
        let (title, color) = outbound == "block" ? ("Block", Theme.coral)
            : outbound == "direct" ? ("Direct", Theme.sky) : ("Proxy", Theme.mint)
        Text(title)
            .font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 3).background(color.opacity(0.14), in: Capsule())
    }
}

struct IconButton: View {
    let icon: String
    let help: String
    var active = false
    var size: CGFloat = 32
    let action: () -> Void

    var body: some View {
        Hovering { over in
            Button(action: action) {
                Image(systemName: icon)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(active ? Theme.mint : .white.opacity(over ? 1 : 0.7))
                    .frame(width: size, height: size)
                    .background(Color.white.opacity(over ? 0.1 : 0.05), in: RoundedRectangle(cornerRadius: size * 0.31, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct PillButton: View {
    let title: String
    let icon: String
    var prominent = false
    let action: () -> Void

    var body: some View {
        Hovering { over in
            Button(action: action) {
                Label(title, systemImage: icon)
                    .lineLimit(1).fixedSize()
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundStyle(prominent ? Theme.background : .white)
                    .background {
                        if prominent { Capsule().fill(Theme.accent).brightness(over ? 0.06 : 0) }
                        else { Capsule().fill(Color.white.opacity(over ? 0.13 : 0.07)) }
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.dim)
            TextField("Search servers", text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(Theme.dim)
            }
        }
        .padding(.horizontal, 11).frame(height: 32)
        .panel(10, fill: Theme.raised)
    }
}

struct PowerButton: View {
    @ObservedObject var store: Store
    var size: CGFloat

    var body: some View {
        let on = store.status == .on
        Hovering { over in
            Button {
                Task { await store.toggleConnection() }
            } label: {
                ZStack {
                    ForEach(0..<2, id: \.self) { ring in
                        Circle()
                            .strokeBorder(store.status.color.opacity(on ? 0.22 - Double(ring) * 0.11 : 0.09 - Double(ring) * 0.04))
                            .frame(width: size * (1.28 + CGFloat(ring) * 0.3), height: size * (1.28 + CGFloat(ring) * 0.3))
                    }
                    Circle()
                        .fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.raised))
                        .overlay(Circle().strokeBorder(Color.white.opacity(on ? 0.25 : 0.1)))
                        .frame(width: size, height: size)
                        .shadow(color: on ? Theme.mint.opacity(0.55) : .black.opacity(0.4), radius: size * 0.22)
                    if store.status == .connecting {
                        ProgressView().controlSize(size > 80 ? .large : .small)
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: size * 0.34, weight: .bold))
                            .foregroundStyle(on ? Theme.background : .white)
                    }
                }
                .frame(width: size, height: size)
                .scaleEffect(over ? 1.04 : 1)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: store.status)
        .accessibilityLabel(on ? "Disconnect" : "Connect")
    }
}

struct LatencyPill: View {
    let ms: Int?
    let testing: Bool

    var body: some View {
        if testing {
            ProgressView().controlSize(.mini).frame(width: 52)
        } else if let ms {
            Text(ms > 0 ? "\(ms) ms" : "timeout")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.latency(ms))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.latency(ms).opacity(0.13), in: Capsule())
        }
    }
}

/// Three bars and the delay, or what went wrong.
struct Signal: View {
    let ms: Int?
    let testing: Bool

    var body: some View {
        HStack(spacing: 6) {
            if testing {
                ProgressView().controlSize(.mini)
            } else if let ms {
                if ms == 0 {
                    Text("timeout").foregroundStyle(Theme.coral)
                } else {
                    Text("\(ms) ms").foregroundStyle(Theme.dim)
                    let bars = ms < 300 ? 3 : ms < 800 ? 2 : 1
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(0..<3, id: \.self) { i in
                            Capsule().fill(i < bars ? Theme.latency(ms) : Color.white.opacity(0.12))
                                .frame(width: 3, height: 5 + CGFloat(i) * 3.5)
                        }
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .medium).monospacedDigit())
        .frame(minWidth: 62, alignment: .trailing)
    }
}

struct ServerRow: View {
    @ObservedObject var store: Store
    let node: Node
    var compact = false

    var body: some View {
        let selected = store.current?.tag == node.tag
        let favorite = store.favorites.contains(node.tag)
        let (flag, name) = flagAndName(node.tag)
        Hovering { over in
            HStack(spacing: 8) {
                Button {
                    Task { await store.select(node.tag) }
                } label: {
                    HStack(spacing: 11) {
                        Text(flag)
                            .font(.system(size: compact ? 16 : 19))
                            .frame(width: compact ? 24 : 34, height: compact ? 22 : 30)
                            .background(Color.white.opacity(compact ? 0 : 0.05), in: RoundedRectangle(cornerRadius: 8))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.system(size: 13, weight: selected ? .semibold : .medium)).lineLimit(1)
                            if !compact {
                                Text("\(node.type.uppercased())  ·  \(node.server)")
                                    .font(.system(size: 10)).foregroundStyle(Theme.dim).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])

                if over || favorite {
                    Button { store.toggleFavorite(node.tag) } label: {
                        Image(systemName: favorite ? "star.fill" : "star")
                            .font(.system(size: 11))
                            .foregroundStyle(favorite ? Theme.amber : Theme.dim)
                            .frame(width: 18, height: 18)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(favorite ? "Remove from favorites" : "Add to favorites")
                    .accessibilityLabel(favorite ? "Remove from favorites" : "Add to favorites")
                }
                Signal(ms: store.latency[node.tag], testing: store.testing.contains(node.tag))
            }
            .padding(.leading, 10).padding(.trailing, 12)
            .frame(height: compact ? 34 : 48)
            .background {
                if selected {
                    LinearGradient(colors: [Theme.mint.opacity(0.2), Theme.sky.opacity(0.06)], startPoint: .leading, endPoint: .trailing)
                } else {
                    Color.white.opacity(over ? 0.055 : 0)
                }
            }
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(Theme.accent).frame(width: 3).padding(.vertical, 9) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .contextMenu {
            Button("Test latency") { Task { await store.test([node.tag]) } }
            Button(favorite ? "Remove from favorites" : "Add to favorites") { store.toggleFavorite(node.tag) }
        }
    }
}

struct Sparkline: Shape {
    let values: [Int]
    var closed = false

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let top = CGFloat(max(values.max() ?? 0, 4096))
        let points = values.enumerated().map { i, v in
            CGPoint(x: rect.width * CGFloat(i) / CGFloat(max(values.count - 1, 1)),
                    y: rect.height - (rect.height - 2) * CGFloat(v) / top - 1)
        }
        guard let first = points.first else { return path }
        path.move(to: first)
        points.dropFirst().forEach { path.addLine(to: $0) }
        if closed {
            path.addLine(to: CGPoint(x: rect.width, y: rect.height))
            path.addLine(to: CGPoint(x: 0, y: rect.height))
            path.closeSubpath()
        }
        return path
    }
}

struct MessageBar: View {
    @ObservedObject var store: Store
    var body: some View {
        if let message = store.message {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                Text(message).font(.system(size: 12)).lineLimit(3)
                Spacer(minLength: 4)
                Button { store.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
            }
            .foregroundStyle(Theme.amber)
            .padding(10)
            .background(Theme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
    }
}
