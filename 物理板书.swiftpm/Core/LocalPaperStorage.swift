import Foundation

/// All paths are relative to one notebook's root. Never look for another
/// notebook in a parent directory, shared container, or system backup.
struct LocalPaperStorage {
    static let relief = ".physicsink-relief"
    let root: URL
    private var fm: FileManager { .default }

    struct Unavailable: LocalizedError {
        let label: String
        let missing: Bool
        var errorDescription: String? {
            "\(label)\(missing ? "缺失" : "已损坏")，没有可用的本机副本。原文件未改动，请从备份添加副本。"
        }
    }
    #if STORAGE_PROBE
    // Only the temporary Catalyst test target compiles this fault injector.
    @MainActor static var beforeWrite: ((URL) throws -> Void)?
    #endif

    private func type(_ url: URL) throws -> FileAttributeType? {
        do { return try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
    }

    func reliefFolder(create: Bool) throws -> URL {
        var dir = root.appendingPathComponent(Self.relief, isDirectory: true)
        let kind = try type(dir)
        if kind == nil {
            guard create else { return dir }
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        } else if kind != .typeDirectory {
            throw InkError.problem("本机恢复目录不可用，未改动原件。")
        }
        if create && (try? dir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) != true {
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try dir.setResourceValues(flags)
        }
        return dir
    }

    func isRegular(_ url: URL) throws -> Bool { try type(url) == .typeRegular }

    // fileExists follows symlinks and reports both a dangling link and an
    // unreadable path as absent. Treat only ENOENT as an optional record.
    func regularFileIfPresent(_ url: URL) throws -> Bool {
        guard let kind = try type(url) else { return false }
        guard kind == .typeRegular else { throw InkError.problem("本机笔记文件类型异常，未覆盖原件。") }
        return true
    }

    func bytes(_ url: URL) throws -> Data? {
        guard try regularFileIfPresent(url) else { return nil }
        return try Data(contentsOf: url)
    }

    @MainActor private func atomic(_ bytes: Data, at url: URL) throws {
        #if STORAGE_PROBE
        try Self.beforeWrite?(url)
        #endif
        if let kind = try type(url), kind != .typeRegular {
            throw InkError.problem("本机保存位置异常，原件未改动。请检查设备存储后重试。")
        }
        #if os(iOS) && !targetEnvironment(macCatalyst)
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: url, options: .atomic)
        #endif
    }

    // A corrupt original remains discoverable at the top level, with its
    // original name in the new filename. No archive references this copy.
    func retainOriginal(_ file: URL, bytes: Data) throws -> String {
        let name = "损坏原件-" + file.lastPathComponent + "-" + UUID().uuidString + ".original"
        let retained = root.appendingPathComponent(name)
        #if os(iOS) && !targetEnvironment(macCatalyst)
        try bytes.write(to: retained, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: retained, options: .withoutOverwriting)
        #endif
        guard try Data(contentsOf: retained) == bytes else {
            throw InkError.problem("无法核对原文件，已停止自动修复。请先释放设备空间。")
        }
        return name
    }

    /// Keep an independent, byte-for-byte copy of the latest good data.
    /// A hard link alone could also be damaged by an in-place truncation.
    @MainActor private func mirror(_ bytes: Data, for file: URL, warn: (String) -> Void) {
        do {
            let copy = try reliefFolder(create: true).appendingPathComponent(file.lastPathComponent)
            try atomic(bytes, at: copy)
        } catch {
            warn("原稿已保存，但本机恢复副本未能更新。请检查剩余空间，并尽快备份。")
        }
    }

    @MainActor func commit(_ bytes: Data, to file: URL, warn: (String) -> Void) throws {
        try atomic(bytes, at: file)
        mirror(bytes, for: file, warn: warn)
    }

    @MainActor func select(_ value: Data) throws {
        try atomic(value, at: reliefFolder(create: true).appendingPathComponent("selection.json"))
    }

    /// Only a decode failure is a damaged record. Permission or protection
    /// errors must not be mistaken for a blank notebook or trigger replacement.
    @MainActor func load<T>(_ file: URL, label: String, expected: Bool,
                            decode: (Data) throws -> T, warn: (String) -> Void) throws -> T? {
        let original = try bytes(file)
        if let original, !original.isEmpty, let value = try? decode(original) {
            // Seed older installations on first access and repair stale mirrors.
            let copy = try? bytes(reliefFolder(create: false).appendingPathComponent(file.lastPathComponent))
            if copy != original { mirror(original, for: file, warn: warn) }
            return value
        }
        guard original != nil || expected else { return nil }
        let copy = try reliefFolder(create: false).appendingPathComponent(file.lastPathComponent)
        guard let bytes = try bytes(copy), !bytes.isEmpty, let value = try? decode(bytes) else {
            throw Unavailable(label: label, missing: original == nil)
        }
        let name = try original.map { try retainOriginal(file, bytes: $0) }
        try atomic(bytes, at: file)
        let notice = name.map { "损坏原件保留为“\($0)”。" } ?? "原文件缺失。"
        warn(label + "已从最近可读的本机副本恢复。" + notice + "请核对后备份。")
        return value
    }

    // Only consult recovery data when a sidecar is actually missing. The
    // canonical empty records written after erasure convey no user content.
    func missingMetadata(_ file: URL) -> Bool {
        do {
            if try regularFileIfPresent(file) { return false }
            let copy = try reliefFolder(create: false).appendingPathComponent(file.lastPathComponent)
            guard try regularFileIfPresent(copy) else { return false }
            let info = try fm.attributesOfItem(atPath: copy.path)
            let blank = [Data("[]".utf8), Data(#"{"values":[]}"#.utf8)]
            // Never read a large page's mirror merely to preflight an export.
            guard let size = info[.size] as? NSNumber, blank.contains(where: { $0.count == size.intValue }),
                  let data = try bytes(copy) else { return true }
            return !blank.contains(data)
        } catch {
            // An inaccessible mirror cannot establish that a sidecar was
            // never saved. Let the caller report it instead of omitting it.
            return true
        }
    }

    /// Older sheets may never have had a layout or corrections file. Only
    /// request a missing one when this same sheet has a local recovery record.
    /// No record may revive an intentionally cleared sheet.
    @MainActor func loadMetadata<T>(_ file: URL, label: String, hasWriting: Bool,
                                    decode: (Data) throws -> T, warn: (String) -> Void) throws -> T? {
        guard hasWriting else {
            // Check any existing original before allowing a future overwrite,
            // but do not bring old layout into a blank page.
            if let data = try bytes(file) { _ = try decode(data) }
            return nil
        }
        return try load(file, label: label, expected: missingMetadata(file), decode: decode, warn: warn)
    }

    @MainActor func saveMetadata<T: Encodable>(_ value: T, to file: URL, label: String, warn: (String) -> Void) throws {
        do { try commit(JSONEncoder().encode(value), to: file, warn: warn) }
        catch {
            throw InkError.problem("\(label)尚未保存，当前内容仍在画布。请勿关闭应用，检查空间和文件权限后重试。")
        }
    }

    static func error(_ error: Error, saving: Bool) -> Error {
        if error is InkError || error is Unavailable || error is CancellationError { return error }
        let code = (error as? CocoaError)?.code
        if code == .fileWriteOutOfSpace {
            return InkError.problem("设备空间不足，最新笔迹尚未写入。请勿关闭应用，释放空间后再次翻页或保存。")
        }
        if !saving {
            return InkError.problem("无法读取本机笔记。请确认设备已解锁且文件可读取，原件未改动。")
        }
        if code == .fileWriteNoPermission || code == .fileWriteVolumeReadOnly {
            return InkError.problem("无法写入本机笔记，当前笔迹仍在画布。请勿关闭应用，检查文件权限后重试。")
        }
        return InkError.problem("本机保存未完成，当前笔迹仍在画布。请勿关闭应用，检查剩余空间后重试。")
    }
}
