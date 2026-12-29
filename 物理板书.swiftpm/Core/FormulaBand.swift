import Foundation

/// One local, horizontal run of writing guides. It carries geometry, never
/// generated text. Blank cells do not participate in transcription or export.
struct FormulaBand: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case math, integral, integralSign, differential, partial, chemistry, reaction, isotope, decay
    }
    enum Variable: String, Codable, Sendable, CaseIterable {
        case x, t, custom
        var role: FormulaRole {
            switch self { case .x: return .x; case .t: return .t; case .custom: return .variable }
        }
    }
    let start: CellAddress
    let kind: Kind
    let count: Int
    let variable: Variable
    // Closing the quick ∫ guide must not change pending ink into a letter.
    // Keep the role until the last stroke in this cell has been erased.
    private var retained: Bool?
    var isRetainedSign: Bool { kind == .integralSign && retained == true }
    func retainingSign() -> Self {
        var copy = self
        if kind == .integralSign { copy.retained = true }
        return copy
    }

    init(start: CellAddress, kind: Kind, count: Int = 1, variable: Variable = .x) {
        self.start = start
        self.kind = kind
        self.count = count
        self.variable = variable
    }
    func at(_ point: CellAddress) -> Self {
        let moved = Self(start: point, kind: kind, count: count, variable: variable)
        return isRetainedSign ? moved.retainingSign() : moved
    }
    var roles: [FormulaRole] {
        // JSON is also an import surface. Bound counts before allocating.
        guard (1...37).contains(count) else { return [] }
        switch kind {
        case .math: return Array(repeating: .math, count: count)
        case .integral: return [.integral] + Array(repeating: .math, count: count) + [.differential, variable.role]
        case .integralSign: return [.integral]
        case .differential: return [.differential, variable.role]
        case .partial: return [.partial, variable.role]
        case .chemistry: return Array(repeating: .chemical, count: count)
        case .reaction:
            let side = [FormulaRole](repeating: .chemical, count: count)
            return side + [.arrow] + side
        case .isotope: return [.numbers, .element]
        case .decay: return [.numbers, .element, .arrow, .numbers, .element, .plus, .numbers, .element]
        }
    }
    func contains(_ a: CellAddress) -> Bool {
        a.row == start.row && a.col >= start.col && start.col >= 0 && a.col - start.col < roles.count
    }

    /// Valid for the actual leaf size, or the largest possible page when an
    /// imported PDF's exact aspect ratio is not available yet.
    static func mapping(_ bands: [Self], cols: Int, rows: Int) -> [CellAddress: FormulaRole]? {
        guard cols > 0, rows > 0, bands.count <= 37 * 37 else { return bands.isEmpty ? [:] : nil }
        var map = [CellAddress: FormulaRole]()
        for band in bands {
            let a = band.start, roles = band.roles
            guard (band.retained != true || band.kind == .integralSign),
                  !roles.isEmpty, (0..<rows).contains(a.row), (0..<cols).contains(a.col),
                  roles.count <= cols - a.col else { return nil }
            for (n, role) in roles.enumerated() {
                let cell = CellAddress(row: a.row, col: a.col + n)
                guard map.updateValue(role, forKey: cell) == nil else { return nil }
            }
        }
        return map
    }
}

enum FormulaRole: String, Codable, Sendable {
    case math, integral, differential, partial, x, t, variable, chemical, numbers, element, arrow, plus

    var scripts: Bool { self == .integral || self == .math || self == .chemical }
    var slots: [CellSlot] {
        if self == .numbers { return [.upper, .lower] }
        return scripts ? [.base, .upper, .lower] : [.base]
    }
    // All outlines, placeholder text and typeset boxes share paper coordinates.
    func unit(_ slot: CellSlot) -> CGRect {
        if self == .numbers, slot.isScript {
            return CGRect(x: 0.055, y: slot == .upper ? 0.053 : 0.537, width: 0.89, height: 0.41)
        }
        if scripts {
            if slot.isScript {
                return CGRect(x: 0.632, y: slot == .upper ? 0.041 : 0.625, width: 0.334, height: 0.334)
            }
            if self == .integral { return CGRect(x: 0.048, y: 0.068, width: 0.53, height: 0.864) }
            return CGRect(x: 0.05, y: 0.183, width: 0.54, height: 0.634)
        }
        // Keep both letters inside their own cells but bring a differential
        // toward its variable. Ink can still occupy either full square.
        if self == .differential || self == .partial {
            return CGRect(x: 0.39, y: 0.183, width: 0.57, height: 0.634)
        }
        if self == .x || self == .t || self == .variable {
            return CGRect(x: 0.045, y: 0.183, width: 0.57, height: 0.634)
        }
        return CGRect(x: 0.08, y: 0.183, width: 0.84, height: 0.634)
    }
    func hint(_ slot: CellSlot) -> String? {
        if self == .numbers { return slot == .upper ? "A" : "Z" }
        guard slot == .base else { return nil }
        switch self {
        case .integral: return "∫"
        case .differential: return "d"
        case .partial: return "∂"
        case .x: return "x"
        case .t: return "t"
        case .arrow: return "→"
        case .plus: return "+"
        default: return nil
        }
    }
}
