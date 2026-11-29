import Foundation

public enum Money {
    /// "1.234,56 €" — formattazione italiana fissa, identica su ogni dispositivo.
    public static func format(_ cents: Int64, currency: String = "EUR") -> String {
        let a = cents.magnitude
        var intPart = String(a / 100)
        var groups: [String] = []
        while intPart.count > 3 {
            groups.insert(String(intPart.suffix(3)), at: 0)
            intPart.removeLast(3)
        }
        groups.insert(intPart, at: 0)
        let symbol = currency == "EUR" ? "€" : currency
        return (cents < 0 ? "-" : "") + groups.joined(separator: ".") + "," + String(format: "%02d", Int(a % 100)) + "\u{00A0}" + symbol
    }

    public static func formatSigned(_ cents: Int64, currency: String = "EUR") -> String {
        (cents > 0 ? "+" : cents < 0 ? "−" : "") + format(abs(cents), currency: currency)
    }

    /// "12,50" / "12.5" / "1.234,56" / "1,234.56" / "-5" → centesimi. nil se non valido.
    public static func parse(_ input: String) -> Int64? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "€", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\u{00A0}", with: "")
        guard !s.isEmpty else { return nil }
        let lastComma = s.lastIndex(of: ",")
        let lastDot = s.lastIndex(of: ".")
        if let c = lastComma, let d = lastDot {
            s = c > d ? s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
                      : s.replacingOccurrences(of: ",", with: "")
        } else if lastComma != nil {
            s = s.replacingOccurrences(of: ",", with: ".")
        }
        var negative = false
        if s.hasPrefix("-") { negative = true; s.removeFirst() } else if s.hasPrefix("+") { s.removeFirst() }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, let intPart = parts.first, !intPart.isEmpty || parts.count == 2,
              intPart.allSatisfy(\.isNumber) else { return nil }
        var frac = parts.count == 2 ? String(parts[1]) : ""
        guard frac.allSatisfy(\.isNumber), !(intPart.isEmpty && frac.isEmpty) else { return nil }
        // arrotonda (half up) oltre il secondo decimale
        var roundUp = false
        if frac.count > 2 {
            roundUp = (frac[frac.index(frac.startIndex, offsetBy: 2)].wholeNumberValue ?? 0) >= 5
            frac = String(frac.prefix(2))
        }
        frac = frac.padding(toLength: 2, withPad: "0", startingAt: 0)
        guard intPart.count <= 15, let i = Int64(intPart.isEmpty ? "0" : String(intPart)), let f = Int64(frac) else { return nil }
        let v = i * 100 + f + (roundUp ? 1 : 0)
        return negative ? -v : v
    }

    /// Centesimi → "12,50" (senza simbolo), per i campi di input e il CSV.
    public static func plain(_ cents: Int64) -> String {
        let sign = cents < 0 ? "-" : ""
        let a = abs(cents)
        return sign + "\(a / 100)," + String(format: "%02d", a % 100)
    }
}
