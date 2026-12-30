import Foundation

/// The shipped vector pages are set at 36 points per em. Use the same
/// optical size for a fraction recognized in a writing grid of this pitch.
enum FormulaSizing {
    static let plateEm:CGFloat = 36
    static func scale(for step:CGFloat)->CGFloat {max(0.65,min(1.6,step*0.72/plateEm))}
}

/// A local rectangle of writing guides. It carries geometry, never
/// generated text. Blank cells do not participate in transcription or export.
struct FormulaBand: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable, CaseIterable {
        case math, integral, integralSign, differential, partial, chemistry, reaction, isotope, decay
        case fraction, stackedFraction, compoundFraction, radical, vector, overline, derivative, secondDerivative
        case summation, limit, dot, doubleDot, condition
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
    var rows: Int {
        switch kind {
        case .stackedFraction:return 2
        case .compoundFraction:return 4
        default:return 1
        }
    }
    var dimensions: String {
        rows == 1 ? "\(roles.count) 格":"\(roles.count) 列 × \(rows) 行"
    }
    // Zero, one or three horizontal guides. Heights are specified in grid units.
    var separators: [Int] { rows>1 ? Array(1..<rows) : [] }
    func inset(at row:Int)->CGFloat {rows == 4 && row != 2 ? 0.23:0.035}
    var roles: [FormulaRole] {
        // JSON is also an import surface. Bound counts before allocating.
        guard (1...37).contains(count) else { return [] }
        switch kind {
        case .math, .stackedFraction, .compoundFraction: return Array(repeating: .math, count: count)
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
        // A distinct first role prevents a run from consuming a second
        // adjacent template, even after the page is restored or moved.
        case .fraction: return [.fraction] + Array(repeating: .fractionPart, count: count-1)
        case .radical: return [.radical] + Array(repeating: .radicand, count: count-1)
        case .overline: return [.overline] + Array(repeating: .overlinePart, count: count-1)
        case .vector: return [.vector]
        case .derivative: return [.derivative]
        case .secondDerivative: return [.secondDerivative]
        case .summation: return [.summation]
        case .limit: return [.limit]
        case .dot: return [.dot]
        case .doubleDot: return [.doubleDot]
        case .condition: return [.condition]
        }
    }
    func contains(_ a: CellAddress) -> Bool {
        a.pitch == start.pitch &&
            start.row >= 0 && a.row >= start.row && a.row - start.row < rows &&
            start.col >= 0 && a.col >= start.col && a.col - start.col < roles.count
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
                  roles.count <= cols - a.col, band.rows <= rows - a.row else { return nil }
            for offset in 0..<band.rows {
                for (n, role) in roles.enumerated() {
                    let cell = a.offset(row:offset, col:n)
                    guard map.updateValue(role, forKey: cell) == nil else {return nil}
                }
            }
        }
        return map
    }
}

enum FormulaRole: String, Codable, Sendable {
    case math, integral, differential, partial, x, t, variable, chemical, numbers, element, arrow, plus
    case fraction, fractionPart, radical, radicand, vector, overline, overlinePart
    case derivative, secondDerivative, summation, limit, dot, doubleDot, condition

    var structure: FormulaRole? {
        switch self {
        case .fractionPart: return .fraction
        case .radicand: return .radical
        case .overlinePart: return .overline
        case .fraction, .radical, .vector, .overline, .derivative, .secondDerivative,
             .summation, .limit, .dot, .doubleDot, .condition: return self
        default: return nil
        }
    }
    var splitHalves: Bool {
        self == .fraction || self == .fractionPart || self == .derivative || self == .secondDerivative
    }
    var scripts: Bool { self == .integral || self == .math || self == .chemical }
    var slots: [CellSlot] {
        if self == .numbers || splitHalves { return [.upper, .lower] }
        if self == .summation { return [.upper, .base, .lower] }
        if self == .limit { return [.base, .lower] }
        if self == .condition { return [.upper, .base] }
        return scripts ? [.base, .upper, .lower] : [.base]
    }
    // All outlines, placeholder text and typeset boxes share paper coordinates.
    func unit(_ slot: CellSlot) -> CGRect {
        if (self == .numbers || splitHalves), slot.isScript {
            return CGRect(x: 0.055, y: slot == .upper ? 0.053 : 0.537, width: 0.89, height: 0.41)
        }
        switch self {
        case .summation:
            if slot == .base { return CGRect(x:0.22,y:0.334,width:0.56,height:0.332) }
            return CGRect(x:0.05,y:slot == .upper ? 0.036:0.723,width:0.9,height:0.241)
        case .limit:
            return CGRect(x:slot == .base ? 0.035:0.587,y:0.456,width:0.378,height:0.48)
        case .condition:
            return CGRect(x:0.045,y:slot == .upper ? 0.05:0.566,width:0.91,height:0.383)
        case .radical:
            return CGRect(x:0.26,y:0.238,width:0.676,height:0.632)
        case .radicand, .vector, .overline, .overlinePart, .dot, .doubleDot:
            return CGRect(x:0.08,y:0.265,width:0.84,height:0.608)
        default:break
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
        if self == .derivative || self == .secondDerivative {return slot == .upper ? "y":"x"}
        if self == .limit {return slot == .base ? "x":"0"}
        if self == .condition {return slot == .upper ? "加热":"→"}
        if self == .summation {return slot == .base ? "∑":slot == .upper ? "n":"i=1"}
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

    /// Display-only strokes are shared by the picker preview and paper.
    /// All coordinates are fractional cell positions, independent of zoom.
    var guideLines: [[CGPoint]] {
        func p(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
        if splitHalves {return [[p(0.014,0.5),p(0.986,0.5)]]}
        switch self {
        case .radical:
            return [[p(0.035,0.55),p(0.09,0.50),p(0.16,0.81),p(0.24,0.161),p(1,0.161)]]
        case .radicand: return [[p(0,0.161),p(1,0.161)]]
        case .overline, .overlinePart: return [[p(0,0.175),p(1,0.175)]]
        case .vector:
            return [[p(0.19,0.168),p(0.81,0.168)],[p(0.693,0.092),p(0.81,0.168),p(0.693,0.244)]]
        case .limit:
            return [[p(0.427,0.696),p(0.573,0.696)],[p(0.523,0.655),p(0.573,0.696),p(0.523,0.737)]]
        default: return []
        }
    }
    var accent: (text:String,frame:CGRect)? {
        switch self {
        case .dot,.doubleDot: return (self == .dot ? "•":"••",CGRect(x:0.2,y:0.05,width:0.6,height:0.22))
        case .limit: return ("lim",CGRect(x:0.08,y:0.019,width:0.84,height:0.386))
        default:return nil
        }
    }
}
