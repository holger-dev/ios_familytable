import Foundation

/// Eine Menge mit optionaler Einheit, z. B. 1 l, 500 g oder 2 (Stück).
struct Quantity: Hashable, Sendable {
    var value: Double
    var unit: String?

    init(value: Double, unit: String? = nil) {
        self.value = value
        let trimmed = unit?.trimmingCharacters(in: .whitespaces)
        self.unit = (trimmed?.isEmpty ?? true) ? nil : trimmed
    }

    // MARK: Formatieren

    /// Deutsche Schreibweise: 0,5 l · 1,25 kg · 2
    var formatted: String {
        let number = Quantity.format(value)
        guard let unit else { return number }
        return "\(number) \(unit)"
    }

    static func format(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    // MARK: Einheiten umrechnen

    private static let conversions: [String: (base: String, factor: Double)] = [
        "g": ("g", 1), "kg": ("g", 1000), "mg": ("g", 0.001),
        "ml": ("ml", 1), "l": ("ml", 1000), "cl": ("ml", 10), "dl": ("ml", 100),
    ]

    /// Rechnet in die Einheit `target` um, wenn beide Einheiten zusammenpassen (g/kg, ml/l).
    func converted(to target: String?) -> Quantity? {
        let from = unit?.lowercased()
        let to = target?.lowercased()
        if from == to { return Quantity(value: value, unit: target) }
        guard let from, let to,
              let a = Quantity.conversions[from], let b = Quantity.conversions[to],
              a.base == b.base else { return nil }
        return Quantity(value: value * a.factor / b.factor, unit: target)
    }

    // MARK: Parsen

    private static let unicodeFractions: [Character: Double] = [
        "½": 0.5, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "¼": 0.25, "¾": 0.75, "⅛": 0.125,
    ]

    /// Liest eine Mengenangabe vom Anfang eines Textes.
    /// "1 l Milch" → (1 l, "Milch"), "1/2 TL Salz" → (0,5 TL, "Salz"), "1,5kg Mehl" → (1,5 kg, "Mehl").
    /// Die Einheit wird nur übernommen, wenn sie bekannt ist; sonst gehört das Wort zum Namen ("2 Eier").
    static func parseLeading(_ text: String) -> (quantity: Quantity?, rest: String) {
        var scanner = Substring(text.trimmingCharacters(in: .whitespaces))
        guard let value = scanNumber(&scanner) else {
            return (nil, String(scanner))
        }
        scanner = scanner.drop(while: { $0 == " " })

        // Einheit direkt nach der Zahl
        let word = scanner.prefix(while: { $0.isLetter || $0 == "." })
        let normalized = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        if let unit = knownUnits[normalized] {
            let rest = scanner.dropFirst(word.count).drop(while: { $0 == " " })
            return (Quantity(value: value, unit: unit), String(rest))
        }
        return (Quantity(value: value), String(scanner))
    }

    /// Liest eine Zahl wie "1", "1,5", "1.5", "1/2", "1 1/2", "½" oder "1½".
    private static func scanNumber(_ s: inout Substring) -> Double? {
        let original = s
        func isDigit(_ c: Character) -> Bool { c.isASCII && c.isNumber }
        var total: Double = 0
        var found = false

        func scanSimple() -> Double? {
            let digits = s.prefix(while: { isDigit($0) || $0 == "," || $0 == "." })
            guard let first = digits.first, isDigit(first) else { return nil }
            s = s.dropFirst(digits.count)
            return Double(digits.replacingOccurrences(of: ",", with: "."))
        }

        if let first = scanSimple() {
            found = true
            // Bruch "1/2"
            if s.first == "/" {
                var probe = s.dropFirst()
                let denom = probe.prefix(while: isDigit)
                if let d = Double(denom), d != 0 {
                    probe = probe.dropFirst(denom.count)
                    s = probe
                    total = first / d
                } else {
                    total = first
                }
            } else {
                total = first
                // gemischte Zahl "1 1/2"
                var probe = s.drop(while: { $0 == " " })
                let num = probe.prefix(while: isDigit)
                if !num.isEmpty, probe.dropFirst(num.count).first == "/" {
                    probe = probe.dropFirst(num.count + 1)
                    let denom = probe.prefix(while: isDigit)
                    if let n = Double(num), let d = Double(denom), d != 0 {
                        total += n / d
                        s = probe.dropFirst(denom.count)
                    }
                }
            }
        }
        if let c = s.first, let fraction = unicodeFractions[c] {
            total += fraction
            found = true
            s = s.dropFirst()
        }
        if !found { s = original }
        return found ? total : nil
    }

    /// Bekannte Einheiten (klein geschrieben) → Schreibweise in der App.
    static let knownUnits: [String: String] = [
        "g": "g", "gr": "g", "gramm": "g", "kg": "kg", "kilo": "kg", "mg": "mg",
        "ml": "ml", "l": "l", "liter": "l", "cl": "cl", "dl": "dl",
        "el": "EL", "tl": "TL", "msp": "Msp.", "prise": "Prise", "prisen": "Prise",
        "stück": "Stück", "stk": "Stück", "st": "Stück",
        "becher": "Becher", "dose": "Dose", "dosen": "Dose", "pck": "Pck.", "päckchen": "Pck.",
        "packung": "Packung", "bund": "Bund", "zehe": "Zehe", "zehen": "Zehe",
        "scheibe": "Scheibe", "scheiben": "Scheibe", "tasse": "Tasse", "tassen": "Tasse",
        "glas": "Glas", "flasche": "Flasche", "flaschen": "Flasche", "handvoll": "Handvoll",
    ]
}
