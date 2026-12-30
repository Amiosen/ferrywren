import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
}

enum Theme {
    static let background = Color(hex: 0x0A0D14)
    static let surface = Color(hex: 0x121723)
    static let raised = Color(hex: 0x1A2132)
    static let stroke = Color.white.opacity(0.07)
    static let dim = Color.white.opacity(0.52)
    static let mint = Color(hex: 0x3DE8B0)
    static let sky = Color(hex: 0x3BA7FF)
    static let amber = Color(hex: 0xFFB84D)
    static let coral = Color(hex: 0xFF6B7A)
    static let violet = Color(hex: 0x8B7CFF)
    static let accent = LinearGradient(colors: [mint, sky], startPoint: .topLeading, endPoint: .bottomTrailing)

    static func latency(_ ms: Int) -> Color { ms == 0 ? coral : ms < 300 ? mint : ms < 800 ? amber : coral }
}

extension Status {
    var title: String {
        switch self {
        case .off: "Not connected"
        case .connecting: "Connecting…"
        case .on: "Protected"
        }
    }
    var color: Color {
        switch self {
        case .off: Theme.dim
        case .connecting: Theme.amber
        case .on: Theme.mint
        }
    }
}

func speed(_ bytes: Int) -> String {
    bytes < 1024 ? "\(bytes) B/s" : ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary) + "/s"
}

/// Splits a server name into a flag and the remaining title.
func flagAndName(_ tag: String) -> (String, String) {
    let regional = { (c: Character) in c.unicodeScalars.allSatisfy { (0x1F1E6...0x1F1FF).contains($0.value) } }
    if let flag = tag.first(where: regional) {
        let name = tag.filter { $0 != flag }.trimmingCharacters(in: CharacterSet(charactersIn: " -|_·"))
        return (String(flag), name.isEmpty ? tag : name)
    }
    let countries = ["germany": "DE", "netherlands": "NL", "finland": "FI", "france": "FR", "turkey": "TR",
                     "usa": "US", "united states": "US", "uk": "GB", "united kingdom": "GB", "england": "GB",
                     "sweden": "SE", "japan": "JP", "singapore": "SG", "canada": "CA", "russia": "RU",
                     "armenia": "AM", "uae": "AE", "emirates": "AE", "poland": "PL", "austria": "AT",
                     "switzerland": "CH", "italy": "IT", "spain": "ES", "india": "IN", "iran": "IR",
                     "hong kong": "HK", "آلمان": "DE", "هلند": "NL", "فنلاند": "FI", "فرانسه": "FR", "ترکیه": "TR",
                     "آمریکا": "US", "انگلیس": "GB"]
    let words = tag.lowercased().split { !$0.isLetter }.map(String.init)
    let joined = " " + words.joined(separator: " ") + " "
    let codes = Set(countries.values)
    // Two-letter codes only count when written in capitals ("DE-1", not "de").
    let code = tag.split { !$0.isLetter }.map(String.init).first(where: codes.contains)
        ?? countries.first { joined.contains(" \($0.key) ") }?.value
    guard let code else { return ("🌐", tag) }
    let flag = String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }))
    return (flag, tag)
}
