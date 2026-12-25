import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct Request: Codable, Equatable {
    public var action: String
    public var source: String
    public var target: String

    public init(_ action: String, source: String, target: String = "") {
        self.action = action
        self.source = source
        self.target = target
    }
}

public struct Plan: Codable, Equatable {
    public let request: Request
    public let name: String
    public let destination: String
    public let location: String
    public let previous: String
    public let next: String
    public let sourceRevision: String
    public let details: String
    public let related: [String]
    public let warnings: [String]
}

public struct Record: Codable {
    public let id: String
    public let date: Date
    public let project: String?
    public let plan: Plan
    public var state: String
    public var message: String
    public var restored: Date?
}

private let absent = "absent"

func revision(of item: URL, overrideSkillMD: Data? = nil, overrideFiles: [String: Data] = [:], chmodRelativePaths: Set<String> = []) throws -> String {
    if let link = item.symlink { return "link:" + link }
    guard item.exists else { return absent }
    var digest = SHA256Hasher()
    func put(_ value: String) {
        digest.update(data: Data((value + "\u{0}").utf8))
    }
    func record(_ url: URL, relPath: String) throws {
        put(url.lastPathComponent)
        if let link = url.symlink {
            put("pointer")
            put(link)
            return
        }
        let attrs = try fm.attributesOfItem(atPath: url.path)
        let perm: Any
        if chmodRelativePaths.contains(relPath) {
            let currentMode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
            perm = NSNumber(value: currentMode | 0o111)
        } else {
            perm = attrs[.posixPermissions] ?? 0
        }
        put(String(describing: perm))
        switch attrs[.type] as? FileAttributeType {
        case .typeDirectory:
            put("directory")
            let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            for child in children.sorted(by: { $0.path < $1.path }) {
                let childRel = relPath.isEmpty ? child.lastPathComponent : "\(relPath)/\(child.lastPathComponent)"
                try record(child, relPath: childRel)
            }
            put("end")
        case .typeRegular:
            put("file")
            if relPath == "SKILL.md", let overrideData = overrideSkillMD {
                put(String(overrideData.count))
                digest.update(data: overrideData)
            } else if let overrideData = overrideFiles[relPath] {
                put(String(overrideData.count))
                digest.update(data: overrideData)
            } else {
                put(String(describing: attrs[.size] ?? 0))
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                while let data = try file.read(upToCount: 128 * 1024), !data.isEmpty { digest.update(data: data) }
            }
        default:
            throw DockError("无法为特殊文件创建快照，\(url.path)")
        }
    }
    // The root can be renamed while staging a copy. Only hash its contents and mode.
    if item.directory {
        let attrs = try fm.attributesOfItem(atPath: item.path)
        put(String(describing: attrs[.posixPermissions] ?? 0))
        let children = try fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil)
        for child in children.sorted(by: { $0.path < $1.path }) {
            try record(child, relPath: child.lastPathComponent)
        }
    } else {
        try record(item, relPath: item.lastPathComponent)
    }
    return "tree:" + hex(digest.finalize())
}

private func isInside(_ path: String, _ parent: String) -> Bool {
    path == parent || path.hasPrefix(parent + "/")
}

// Check existing links before copying a tree. External targets must still resolve
// to the same object, including when the parent directory depth changes.
private func validateCopy(_ source: URL, into target: URL) throws {
    func check(_ dir: URL, _ destination: URL) throws {
        for item in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            let future = destination.appendingPathComponent(item.lastPathComponent)
            if let link = item.symlink {
                guard fm.fileExists(atPath: item.path) else {
                    throw DockError("来源含有失效链接，\(item.path)")
                }
                let resolved = item.real.path
                if isInside(resolved, source.path) {
                    let expected = target.path + resolved.dropFirst(source.path.count)
                    let projected = (link.hasPrefix("/") ? link : destination.path + "/" + link) as NSString
                    guard URL(fileURLWithPath: projected.standardizingPath).entryURL.path == expected else {
                        throw DockError("副本中的链接会指向原目录，请改成目录内的相对链接，\(item.path)")
                    }
                } else {
                    let projected = URL(fileURLWithPath: link, relativeTo: URL(fileURLWithPath: destination.path, isDirectory: true))
                    guard projected.real.path == resolved, !isInside(resolved, target.path) else {
                        throw DockError("复制后链接的目标会变化，\(item.path) → \(link)")
                    }
                }
            } else if item.directory {
                try check(item, future)
            }
        }
    }
    try check(source, target)
}

extension Dock {
    private var transactions: URL { store.appendingPathComponent("Transactions") }

    public func preview(_ request: Request) throws -> Plan {
        if request.action == "restore" || request.action == "enable" {
            let record = try fetch(request.source)
            return try restoration(record)
        }

        let snapshot = scan()
        let source = URL(fileURLWithPath: request.source).entryURL
        let installed = snapshot.entries.first { $0.path == source.path }
        let selected = installed ?? inspect(source, root: "import", runtimes: snapshot.environment)
        let related = snapshot.entries.filter { $0.real == selected.real }.map(\.path).sorted()
        let issues = selected.issues.map(\.detail)
        let removal = ["disable", "unlink"].contains(request.action)
        let location: Location
        let target: URL
        let next: String
        let origin: String
        let details: String
        if removal {
            guard let installed, let root = locations.first(where: { $0.key == installed.root }) else {
                throw DockError("请指定已扫描到的入口。")
            }
            if request.action == "unlink", source.symlink == nil {
                throw DockError("所选入口是实体目录，请使用停用。")
            }
            location = root
            target = source
            next = absent
            origin = try revision(of: source)
            details = source.symlink == nil ? "备份整个目录并移出扫描范围。可从已停用列表恢复。" :
                "仅移除这个软链接。源文件与其他独立入口会保留。"
        } else if ["fix", "fix-license", "fix-tmp", "fix-port", "update-desc"].contains(request.action) {
            guard let installed, let root = locations.first(where: { $0.key == installed.root }) else {
                throw DockError("请指定已扫描到的实体 Skill 目录执行修复。")
            }
            guard source.symlink == nil, source.directory else {
                throw DockError("该入口为软链接，请对真实源文件所在目录执行修复。")
            }
            let transform: SkillTransform
            switch request.action {
            case "fix-license":
                transform = try computeLicenseFixTransform(for: source, license: request.target)
            case "fix-tmp":
                transform = try computeConcurrencyTmpFixTransform(for: source, sharedTmpPath: request.target)
            case "fix-port":
                transform = try computeConcurrencyPortFixTransform(for: source, portSpec: request.target)
            case "update-desc":
                transform = try computeDescriptionUpdateTransform(for: source, newDescription: request.target)
            default:
                transform = try computeFixTransform(for: source, folder: selected.folder)
            }
            location = root
            target = source
            origin = try revision(of: source)
            next = try revision(of: source, overrideSkillMD: transform.skillMarkdownData,
                                overrideFiles: transform.fileOverrides,
                                chmodRelativePaths: transform.chmodRelativePaths)
            details = transform.summary
        } else if request.action == "relink" {
            guard let installed, let root = locations.first(where: { $0.key == installed.root }) else {
                throw DockError("请指定已扫描到的软链接入口。")
            }
            guard source.symlink != nil else {
                throw DockError("所选入口不是软链接，无法执行重连。")
            }
            let newTarget = URL(fileURLWithPath: request.target).entryURL
            guard newTarget.directory, newTarget.skillFile.exists else {
                throw DockError("请选择包含 SKILL.md 的有效目标文件夹。")
            }
            let realTarget = newTarget.real.path
            guard !isInside(source.path, realTarget), !isInside(realTarget, source.path) else {
                throw DockError("软链接不能指向自身或父目录。")
            }
            location = root
            target = source
            origin = try revision(of: source)
            next = "link:" + realTarget
            details = "将失效软链接重新指向：\(realTarget)（自动备份原链接，可随时恢复）。"
        } else {
            guard ["link", "copy", "sync", "adapt"].contains(request.action),
                  let root = locations.first(where: { $0.key == request.target }) else {
                throw DockError("请选择有效的操作和目标目录。")
            }
            guard source.directory, !selected.digest.isEmpty else {
                throw DockError("请选择直接包含可读取 SKILL.md 的文件夹。")
            }
            let name = selected.name
            let safe = name.range(of: #"^[a-z0-9]+(?:-[a-z0-9]+)*$"#, options: .regularExpression) != nil && name.count <= 64
            let folder = safe ? name : selected.folder
            let reserved = activeAgents.first { $0.key == root.agent }?.reservedFolders.map { $0.lowercased() } ?? []
            guard !folder.hasPrefix("."), !folder.isEmpty, !folder.contains("/"),
                  !reserved.contains(folder.lowercased()) else {
                throw DockError("目标中无法使用此目录名，\(folder)")
            }
            location = root
            target = root.url.appendingPathComponent(folder)
            let src = source.real.path
            guard !isInside(target.real.path, src), !isInside(src, target.real.path),
                  !isInside(store.path, src) else { throw DockError("来源与目标相同或互相包含。") }
            if request.action == "sync" {
                guard target.directory, target.symlink == nil, snapshot.entries.contains(where: {
                    $0.path == target.path && $0.name == name && !$0.digest.isEmpty
                }) else { throw DockError("同步需要目标下已有同名的独立安装。") }
            } else if request.action == "adapt" {
                if target.exists {
                    guard target.directory, target.symlink == nil else {
                        throw DockError("目标位置已是软链接或非目录，请先解除链接后再生成适配副本。")
                    }
                }
            } else if target.exists {
                throw DockError("目标已存在，\(target.path)。独立安装可使用同步，链接可先解除。")
            }
            origin = try revision(of: source.real)
            if request.action == "link" {
                next = "link:" + src
                details = "创建指向源目录的软链接。修改源文件会影响所有引用它的入口。"
            } else if request.action == "adapt" {
                guard let targetAgent = activeAgents.first(where: { $0.key == root.agent }) else {
                    throw DockError("未找到目标目录对应的 Agent 能力画像。")
                }
                try validateCopy(source.real, into: target)
                let transform = try computeAdaptTransform(for: source.real, targetAgent: targetAgent)
                next = try revision(of: source.real, overrideSkillMD: transform.skillMarkdownData)
                details = transform.summary
            } else {
                try validateCopy(source.real, into: target)
                next = origin
                details = request.action == "sync" ? "先完整备份目标目录，再用所选版本替换目标中的全部文件。" :
                    "复制整个 Skill 目录。之后可以单独修改副本。"
            }
        }
        try validate(target, in: location)
        let old = try revision(of: target)
        guard next != old else { throw DockError("目标已经符合所选状态。") }
        let inPlaceActions: Set<String> = ["fix", "fix-license", "fix-tmp", "fix-port", "update-desc", "relink"]
        if old != absent && !inPlaceActions.contains(request.action) {
            try checkDependents(target, inventory: snapshot)
        }
        return Plan(request: request, name: selected.name, destination: target.path, location: location.key,
                    previous: old, next: next, sourceRevision: origin, details: details,
                    related: related, warnings: issues)
    }
}

extension Dock {
    private func validate(_ target: URL, in location: Location) throws {
        guard target.deletingLastPathComponent().path == location.path,
              !target.lastPathComponent.hasPrefix("."),
              location.url.real.path == location.path else {
            throw DockError("无法在映射到其他位置的安装根目录中安全写入，\(location.path)")
        }
    }

    private func checkDependents(_ target: URL, inventory: Inventory) throws {
        let others = inventory.entries.filter { entry in
            if entry.path == target.path { return false }
            if let link = entry.link {
                let absolute = URL(fileURLWithPath: link, relativeTo: entry.url.deletingLastPathComponent())
                    .absoluteURL.entryURL.path
                if isInside(absolute, target.path) { return true }
            }
            return target.symlink == nil && isInside(entry.real, target.path)
        }
        guard others.isEmpty else {
            throw DockError("其他入口仍依赖此位置。请先处理这些链接，\(others.map(\.path).joined(separator: "、"))")
        }
    }

    private func recordDirectory(_ id: String) -> URL { transactions.appendingPathComponent(id) }

    private func fetch(_ id: String) throws -> Record {
        guard UUID(uuidString: id) != nil else { throw DockError("操作编号无效。") }
        let file = recordDirectory(id).appendingPathComponent("record.json")
        let record = try JSONDecoder().decode(Record.self, from: Data(contentsOf: file))
        guard record.id == id else { throw DockError("记录与编号不匹配。") }
        return record
    }

    private func save(_ record: Record) throws {
        let file = recordDirectory(record.id).appendingPathComponent("record.json")
        try JSONEncoder().encode(record).write(to: file, options: .atomic)
    }

    public func history() throws -> [Record] {
        guard transactions.exists else { return [] }
        return try fm.contentsOfDirectory(atPath: transactions.path)
            .filter { UUID(uuidString: $0) != nil && recordDirectory($0).appendingPathComponent("record.json").exists }
            .map(fetch).filter { $0.project == nil || $0.project == project?.path }
            .sorted { $0.date > $1.date }
    }

    private func restoration(_ record: Record) throws -> Plan {
        let prior = record.plan
        guard ["applied", "pending", "restoring"].contains(record.state),
              let root = locations.first(where: { $0.key == prior.location }),
              record.project == nil || record.project == project?.path else {
            throw DockError("该记录已恢复或超出当前项目范围。")
        }
        let target = URL(fileURLWithPath: prior.destination)
        try validate(target, in: root)
        let current = try revision(of: target)
        let interrupted = record.state != "applied" && current == prior.previous
        guard current == prior.next || interrupted else {
            throw DockError("操作后目标已被改动，已停止恢复以保留新内容。请检查 \(target.path)")
        }
        let inPlaceRestore: Set<String> = ["fix", "fix-license", "fix-tmp", "fix-port", "update-desc", "relink"]
        if !interrupted && current != absent && !inPlaceRestore.contains(prior.request.action) {
            try checkDependents(target, inventory: scan())
        }
        if prior.previous != absent && !interrupted {
            let backup = recordDirectory(record.id).appendingPathComponent("before")
            guard try revision(of: backup) == prior.previous else { throw DockError("快照缺失或已变动。") }
        }
        return Plan(request: Request("restore", source: record.id), name: prior.name,
                    destination: prior.destination, location: root.key, previous: current, next: prior.previous,
                    sourceRevision: prior.previous,
                    details: interrupted ? "目标已处于原始状态，将完成中断的记录。" :
                        (prior.previous == absent ? "移除本次新增的安装入口。" : "恢复操作前的目录内容或原始链接。"),
                    related: prior.related, warnings: [])
    }

    public func apply(_ plan: Plan) throws -> Record {
        try fm.createDirectory(at: transactions, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let fd = open(store.appendingPathComponent("changes.lock").path, O_RDWR | O_CREAT | O_NOFOLLOW, 0o600)
        guard fd != -1 else { throw DockError("无法打开记录目录，\(store.path)") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw DockError("还有一次变更正在进行，请稍后重试。") }
        guard try preview(plan.request) == plan else { throw DockError("来源或目标已变化，请重新预览。") }

        let restoring = plan.request.action == "restore"
        let target = URL(fileURLWithPath: plan.destination)
        var record: Record
        if restoring {
            record = try fetch(plan.request.source)
        } else {
            let root = locations.first { $0.key == plan.location }
            record = Record(id: UUID().uuidString, date: Date(), project: root?.project == true ? project?.path : nil,
                            plan: plan, state: "pending", message: "准备备份")
            try fm.createDirectory(at: recordDirectory(record.id), withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        }
        let backup = recordDirectory(record.id).appendingPathComponent("before")
        let initialState = record.state
        record.state = restoring ? "restoring" : "pending"
        record.message = "准备变更，启动中断后可从记录恢复"
        try save(record)
        do {
            if plan.previous != absent && !restoring {
                try fm.copyItem(at: target, to: backup)
                guard try revision(of: backup) == plan.previous else { throw DockError("操作前快照校验失败。") }
            }
            record.message = "已记录原始状态，等待复检"
            try save(record)
            if plan.previous != plan.next {
                let source = restoring ? backup : URL(fileURLWithPath: plan.request.source).real
                var transform: SkillTransform?
                if !restoring {
                    switch plan.request.action {
                    case "fix":
                        transform = try computeFixTransform(for: target, folder: target.lastPathComponent)
                    case "fix-license":
                        transform = try computeLicenseFixTransform(for: target, license: plan.request.target)
                    case "fix-tmp":
                        transform = try computeConcurrencyTmpFixTransform(for: target, sharedTmpPath: plan.request.target)
                    case "fix-port":
                        transform = try computeConcurrencyPortFixTransform(for: target, portSpec: plan.request.target)
                    case "update-desc":
                        transform = try computeDescriptionUpdateTransform(for: target, newDescription: plan.request.target)
                    case "adapt":
                        if let root = locations.first(where: { $0.key == plan.location }),
                           let agent = activeAgents.first(where: { $0.key == root.agent }) {
                            transform = try computeAdaptTransform(for: source, targetAgent: agent)
                        }
                    default:
                        break
                    }
                }
                try replace(target, source: source, plan: plan, transform: transform)
            }
            record.state = restoring ? "restored" : "applied"
            record.message = restoring ? "已恢复并复检" : "已完成，目标复检通过"
            if restoring { record.restored = Date() }
            try save(record)
            recordAudit(action: restoring ? "change.restore" : "change.\(plan.request.action)",
                        target: plan.name,
                        outcome: "ok",
                        detail: "\(plan.destination) · \(record.message)",
                        beforeRevision: plan.previous,
                        afterRevision: plan.next)
            return record
        } catch {
            let unchanged = (try? revision(of: target)) == plan.previous
            record.state = unchanged ? (restoring ? initialState : "failed") : (restoring ? "restoring" : "pending")
            record.message = "\(plan.destination) · \(error.localizedDescription) · " +
                (unchanged ? "已核实目标为操作前状态" : "目标状态有变化，请在操作记录中检查快照")
            try? save(record)
            recordAudit(action: restoring ? "change.restore" : "change.\(plan.request.action)",
                        target: plan.name,
                        outcome: "failed",
                        detail: record.message,
                        beforeRevision: plan.previous,
                        afterRevision: plan.next)
            throw DockError(record.message)
        }
    }
}

extension Dock {
    // A sibling staging path keeps the atomic rename on the target volume.
    private func replace(_ target: URL, source: URL, plan: Plan, transform: SkillTransform?) throws {
        let parent = target.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staged = parent.appendingPathComponent(".skilldock-" + UUID().uuidString)
        var cleanup = true
        defer { if cleanup && staged.exists { try? fm.removeItem(at: staged) } }
        if plan.next.hasPrefix("link:") {
            try fm.createSymbolicLink(atPath: staged.path, withDestinationPath: String(plan.next.dropFirst(5)))
        } else if plan.next != absent {
            try fm.copyItem(at: source, to: staged)
            if let transform {
                if let newMD = transform.skillMarkdownData {
                    try newMD.write(to: staged.skillFile, options: .atomic)
                }
                for (rel, data) in transform.fileOverrides {
                    try data.write(to: staged.appendingPathComponent(rel), options: .atomic)
                }
                for rel in transform.chmodRelativePaths {
                    let scriptURL = staged.appendingPathComponent(rel)
                    let attrs = try fm.attributesOfItem(atPath: scriptURL.path)
                    let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
                    try fm.setAttributes([.posixPermissions: mode | 0o111], ofItemAtPath: scriptURL.path)
                }
            }
        }
        guard try revision(of: staged) == plan.next, try revision(of: target) == plan.previous,
              parent.real.path == parent.path else { throw DockError("准备期间目标或来源发生变化。") }
        func commit(_ from: URL, _ to: URL, _ flags: Int32) throws {
            #if canImport(Darwin)
            guard renamex_np(from.path, to.path, UInt32(flags)) == 0 else {
                throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
            }
            #else
            if flags == 1 { // RENAME_EXCL equivalent check
                guard !to.exists else { throw DockError("切换文件失败，目标已存在") }
                guard rename(from.path, to.path) == 0 else {
                    throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
                }
            } else {
                let tmpSwap = to.deletingLastPathComponent().appendingPathComponent(".skilldock-swap-" + UUID().uuidString)
                guard rename(to.path, tmpSwap.path) == 0 else {
                    throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
                }
                if rename(from.path, to.path) != 0 {
                    _ = rename(tmpSwap.path, to.path)
                    throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
                }
                if rename(tmpSwap.path, from.path) != 0 {
                    _ = rename(to.path, from.path)
                    _ = rename(tmpSwap.path, to.path)
                    throw DockError("切换文件失败，\(String(cString: strerror(errno)))")
                }
            }
            #endif
        }
        #if canImport(Darwin)
        let exclFlag = Int32(RENAME_EXCL)
        let swapFlag = Int32(RENAME_SWAP)
        #else
        let exclFlag: Int32 = 1
        let swapFlag: Int32 = 2
        #endif
        if plan.next == absent {
            try commit(target, staged, exclFlag)
        } else {
            try commit(staged, target, plan.previous == absent ? exclFlag : swapFlag)
        }
        cleanup = false
        do {
            guard try revision(of: target) == plan.next,
                  try revision(of: staged) == plan.previous else { throw DockError("内容复检失败。") }
            if ["link", "copy", "sync"].contains(plan.request.action) {
                guard try hash(readMarkdown(target.skillFile)) == hash(readMarkdown(source.skillFile)) else {
                    throw DockError("安装后的 SKILL.md 与来源不匹配。")
                }
            }
            cleanup = true
        } catch {
            if plan.next == absent { try commit(staged, target, exclFlag) }
            else if plan.previous == absent { try commit(target, staged, exclFlag) }
            else { try commit(staged, target, swapFlag) }
            cleanup = (try? revision(of: staged)) == plan.next
            throw error
        }
    }
}
