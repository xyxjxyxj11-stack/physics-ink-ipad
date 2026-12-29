import Foundation

/// Explicit, one-glyph corrections only. The saved model contains numeric
/// class labels and aggregate edge directions. It never encodes a Fragment,
/// source image, author, page, stroke, date or position on the paper.
struct PersonalInk: Sendable {
    private enum Language: UInt8, Codable {
        case automaticText, english, automaticMath, physics, greek
        var text: Bool { self == .automaticText || self == .english }
    }

    private struct Scope: Codable, Equatable, Sendable {
        let language: Language
        let slot: CellSlot
        let role: FormulaRole?

        init?(_ item: Fragment, mode: CellMode) {
            guard let cell = item.cell, item.vertical != true else { return nil }
            switch (mode, item.kind) {
            case (.auto, .text): language = .automaticText
            case (.english, .text): language = .english
            case (.auto, .formula): language = .automaticMath
            case (.physics, .formula): language = .physics
            case (.greek, .formula): language = .greek
            default: return nil
            }
            slot = cell.slot
            role = item.role
            if !valid { return nil }
        }

        var valid: Bool {
            if language.text { return role == nil && slot == .whole }
            if role == .variable { return slot == .base }
            return (role == nil || role == .math) && slot != .whole
        }

        func allows(_ code: UInt32) -> Bool {
            guard let token = PersonalInk.tokens[code], let character = token.first else { return false }
            return !language.text || (character.isASCII && character.isLetter)
        }
    }

    /// Histograms of four unsigned edge directions within nine coarse zones.
    /// Quantized aspect, relative size and ink coverage keep a tall capital or
    /// broad marker stroke from matching a smaller, thin example by default.
    private struct Shape: Codable, Sendable {
        let bytes: Data

        init?(_ item: Fragment, _ page: Gray) {
            guard let rect = item.inkFrame, !rect.isEmpty, !rect.isInfinite,
                  !item.frame.isEmpty, !item.frame.isInfinite, item.frame.height.isFinite,
                  page.width > 0, page.height > 0, page.width <= 8192, page.height <= 8192,
                  page.pixels.count == page.width * page.height,
                  rect.minX >= 0, rect.minY >= 0, rect.maxX <= 1.000001, rect.maxY <= 1.000001,
                  rect.intersects(item.frame) else { return nil }
            let width = CGFloat(page.width), height = CGFloat(page.height)
            let region = Box(Int((rect.minX * width).rounded()), Int((rect.minY * height).rounded()),
                             Int((rect.maxX * width).rounded()), Int((rect.maxY * height).rounded()))
            guard let box = page.inkBox(region, below: 185), box.width >= 5, box.height >= 12,
                  max(box.width, box.height) <= 384, box.width * 4 >= box.height,
                  box.width <= box.height * 2, box.width * 5 >= region.width * 4,
                  box.height * 5 >= region.height * 4 else { return nil }
            let scale = CGFloat(box.height) / (height * item.frame.height)
            guard (0.2...1.8).contains(scale) else { return nil }
            let side = 30
            guard let small = try? page.crop(box).resized(side, side) else { return nil }
            let ink = small.pixels.map { 255 - Int($0) }
            let density = ink.reduce(0, +) / (side * side)
            guard (12...175).contains(density) else { return nil }
            var bins = [Int](repeating: 0, count: 36)
            for y in 0..<side {
                for x in 0..<side {
                    let i = y * side + x
                    let dx = (x + 1 < side ? ink[i+1] : 0) - (x > 0 ? ink[i-1] : 0)
                    let dy = (y + 1 < side ? ink[i+side] : 0) - (y > 0 ? ink[i-side] : 0)
                    let ax = abs(dx), ay = abs(dy)
                    // Interpolate between axis and diagonal bins to tolerate a
                    // few degrees of variation in repeated pencil strokes.
                    let index = 4 * (y / 10 * 3 + x / 10)
                    bins[index + (ax > ay ? 0 : 1)] += abs(ax - ay)
                    bins[index + (dx * dy >= 0 ? 2 : 3)] += min(ax, ay)
                }
            }
            let total = bins.reduce(0, +)
            guard total > 0 else { return nil }
            var data = [UInt8(255 * box.width / (box.width + box.height)),
                        UInt8((scale * 128).rounded()), UInt8(density)]
            data += bins.map { UInt8(($0 * 255 + total / 2) / total) }
            bytes = Data(data)
        }

        var valid: Bool {
            guard bytes.count == 39, (51...170).contains(bytes[0]),
                  (25...231).contains(bytes[1]), (12...175).contains(bytes[2]) else { return false }
            return (237...273).contains(bytes.dropFirst(3).reduce(0) { $0 + Int($1) })
        }

        func distance(to other: Shape) -> Int {
            let ratio = abs(Int(bytes[0]) - Int(other.bytes[0]))
            let size = abs(Int(bytes[1]) - Int(other.bytes[1]))
            let coverage = abs(Int(bytes[2]) - Int(other.bytes[2]))
            if ratio > 12 || size > 16 || coverage > 24 { return .max }
            var d = 3 * ratio + 2 * size + coverage
            for i in 3..<39 { d += abs(Int(bytes[i]) - Int(other.bytes[i])) }
            return d
        }
    }

    private struct Example: Codable, Sendable {
        let scope: Scope
        let from: UInt32
        let to: UInt32
        let shape: Shape

        var valid: Bool {
            scope.valid && shape.valid && scope.allows(from) && scope.allows(to) && from != to &&
            PersonalInk.related(from, to)
        }
    }

    private struct Archive: Codable {
        let version: Int
        let samples: [Example]
    }

    private static let tokens: [UInt32: String] = {
        var map = [UInt32: String]()
        for group in QuickChoice.groups {
            for c in group.unicodeScalars {
                let token = String(c)
                guard let character = token.first, character.isLetter || character.isNumber else { continue }
                map[c.value] = token
            }
        }
        return map
    }()
    // Direct membership only. An overlap between two palettes (e.g. Ω)
    // never implies that their other characters are interchangeable.
    private static let families: [UInt32: Set<UInt32>] = {
        var map = [UInt32: Set<UInt32>]()
        for group in QuickChoice.groups {
            let members = group.unicodeScalars.map(\.value).filter { tokens[$0] != nil }
            for code in members { map[code, default: []].formUnion(members) }
        }
        return map
    }()

    private static func symbol(_ item: Fragment) -> UInt32? {
        guard item.value.utf8.count <= 24 else { return nil }
        let token = QuickChoice.display(item.value)
        guard token.unicodeScalars.count == 1, let value = token.unicodeScalars.first?.value,
              tokens[value] != nil else { return nil }
        return value
    }

    private static func related(_ first: UInt32, _ second: UInt32) -> Bool {
        families[first]?.contains(second) == true
    }

    private static let capacity = 128
    private static let maxBytes = 64 * 1024
    private let file: URL?
    private var samples = [Example]()
    // Session-only replay guard. Even if a lasso move changes the sampling
    // scale, the same fragment cannot cast another vote for the same target.
    // No identifier is encoded in the archive.
    private var recent = [(id: UUID, target: UInt32)]()
    var count: Int { samples.count }

    init(folder: URL? = nil) {
        let root = folder ?? (try? Assets.userFolder())
        file = root?.isFileURL == true ? root?.appendingPathComponent("personal-ink-v1.json") : nil
        guard let file, let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let length = values.fileSize, (1...Self.maxBytes).contains(length),
              let bytes = try? Data(contentsOf: file), bytes.count == length,
              let archive = try? JSONDecoder().decode(Archive.self, from: bytes),
              archive.version == 1, archive.samples.count <= Self.capacity,
              archive.samples.allSatisfy(\.valid) else { return }
        for row in archive.samples {
            // Duplicating a record in a damaged archive cannot create a vote.
            guard !samples.contains(where: {
                $0.scope == row.scope && $0.from == row.from && $0.to == row.to &&
                    $0.shape.distance(to: row.shape) < 9
            }) else { samples = []; return }
            samples.append(row)
        }
    }

    /// Called only after an explicit correction has been accepted. Repeating a
    /// tap on the same crop, including after moving it, does not add a vote.
    @discardableResult
    mutating func learn(before: Fragment, after: Fragment, mode: CellMode, snapshot: Gray) throws -> Bool {
        guard before.id == after.id, before.cell == after.cell, before.frame == after.frame,
              before.inkFrame == after.inkFrame, let scope = Scope(before, mode: mode),
              scope == Scope(after, mode: mode),
              let from = Self.symbol(before), let to = Self.symbol(after), from != to,
              scope.allows(from), scope.allows(to), Self.related(from, to),
              !recent.contains(where: { $0.id == before.id && $0.target == to }),
              let shape = Shape(before, snapshot) else { return false }
        if samples.contains(where: {
            $0.scope == scope && $0.from == from && $0.to == to && $0.shape.distance(to: shape) < 9
        }) { return false }
        guard let file else { throw InkError.problem("无法打开个人字形目录。") }
        if FileManager.default.fileExists(atPath: file.path) {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else {
                throw InkError.problem("个人字形文件无效，未保存本次校对。")
            }
        }
        var next = samples
        if next.count >= Self.capacity, let oldest = next.first {
            // Retire a whole decision together with its counterexamples.
            next.removeAll { $0.scope == oldest.scope && Self.related($0.from, oldest.from) }
        }
        next.append(Example(scope: scope, from: from, to: to, shape: shape))
        let data = try JSONEncoder().encode(Archive(version: 1, samples: next))
        guard data.count <= Self.maxBytes else { throw InkError.problem("个人字形记录过大。") }
        try data.write(to: file, options: .atomic)
        samples = next
        if recent.count >= Self.capacity { recent.removeFirst() }
        recent.append((before.id, to))
        return true
    }

    func apply(_ fresh: InkPage, mode: CellMode, snapshot: Gray, fixed: Set<CellMark> = []) -> InkPage {
        guard count >= 3 else { return fresh }
        let blocked = Set(fixed.map(\.at))
        var page = fresh
        for r in page.rows.indices {
            for i in page.rows[r].indices {
                let item = page.rows[r][i]
                guard let mark = item.cell, !blocked.contains(mark.at),
                      let scope = Scope(item, mode: mode), let from = Self.symbol(item),
                      samples.contains(where: { $0.scope == scope && $0.from == from }),
                      let shape = Shape(item, snapshot) else { continue }
                var support = 0, target: UInt32?
                // Count only corrections of this exact reading. Use a wider
                // neighbourhood to veto the suggestion on any conflicting
                // correction, including reversal of a previous suggestion.
                for row in samples where row.scope == scope && Self.related(row.from, from) {
                    let distance = row.shape.distance(to: shape)
                    if distance > 115 { continue }
                    if let target, target != row.to { support = 0; break }
                    target = row.to
                    if row.from == from && distance <= 85 { support += 1 }
                }
                guard support >= 3, let target, let token = Self.tokens[target] else { continue }
                if item.kind == .text { page.rows[r][i].text = token }
                else { page.rows[r][i].latex = QuickChoice.code(token) }
                page.rows[r][i].note = "按个人字形排版，请核对"
            }
        }
        return page
    }

    mutating func clear() throws {
        if let file, FileManager.default.fileExists(atPath: file.path) {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true || values.isSymbolicLink == true else {
                throw InkError.problem("个人字形文件无效，未删除目录。")
            }
            try FileManager.default.removeItem(at: file)
        }
        samples.removeAll()
        recent.removeAll()
    }
}
