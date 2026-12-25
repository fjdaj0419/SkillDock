import Foundation

extension Dock {
    public var lockfileURL: URL {
        if let project {
            let key = hash(Data(project.path.utf8)).prefix(16)
            return store.appendingPathComponent("Locks/project-\(key).lock.json")
        }
        return store.appendingPathComponent("lockfile.json")
    }

    public var lockSnapshotsDir: URL {
        if let project {
            let key = hash(Data(project.path.utf8)).prefix(16)
            return store.appendingPathComponent("Locks/project-\(key)-snapshots")
        }
        return store.appendingPathComponent("Locks/snapshots")
    }

    private func lockSnapshotURL(for name: String) -> URL {
        let slug = hash(Data(name.utf8)).prefix(24)
        return lockSnapshotsDir.appendingPathComponent("\(slug).md")
    }

    public func lockedSnapshot(for name: String) throws -> String {
        let url = lockSnapshotURL(for: name)
        guard url.exists, let data = try? Data(contentsOf: url) else {
            throw DockError("未找到「\(name)」锁定时的 SKILL.md 快照（旧版本锁仅记录了哈希值，重新锁定一次即可保留快照）。")
        }
        return String(decoding: data, as: UTF8.self)
    }

    public func loadLockfile() -> Lockfile? {
        guard lockfileURL.exists,
              let data = try? Data(contentsOf: lockfileURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Lockfile.self, from: data)
    }

    private func writeLockfile(_ lockfile: Lockfile) throws {
        try fm.createDirectory(at: lockfileURL.deletingLastPathComponent(),
                               withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(lockfile).write(to: lockfileURL, options: .atomic)
    }

    @discardableResult
    public func lockSkills(names: [String]? = nil) throws -> Lockfile {
        let inventory = scan()
        var existing = loadLockfile() ?? Lockfile(schemaVersion: 1, updatedAt: Date(), project: project?.path, skills: [])
        var byName = Dictionary(uniqueKeysWithValues: existing.skills.map { ($0.name, $0) })

        let targetSkills: [Skill]
        if let names, !names.isEmpty {
            let requested = Set(names)
            targetSkills = inventory.skills.filter { requested.contains($0.name) }
            if targetSkills.isEmpty {
                throw DockError("未找到要锁定的 Skill：\(names.joined(separator: "、"))")
            }
        } else {
            targetSkills = inventory.skills
        }

        let now = Date()
        for skill in targetSkills {
            guard let primary = skill.entries.first(where: { !$0.digest.isEmpty }) else { continue }
            let sourceDir = URL(fileURLWithPath: primary.real).deletingLastPathComponent()
            let treeRev = (try? revision(of: sourceDir)) ?? "digest:\(primary.digest)"
            let locked = LockedSkill(
                name: skill.name,
                realPath: primary.real,
                treeRevision: treeRev,
                skillDigest: primary.digest,
                version: primary.version,
                entries: skill.entries.map(\.path).sorted(),
                lockedAt: now
            )
            byName[skill.name] = locked
            if let data = try? Data(contentsOf: URL(fileURLWithPath: primary.real)) {
                try? fm.createDirectory(at: lockSnapshotsDir, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
                let snapURL = lockSnapshotURL(for: skill.name)
                try? data.write(to: snapURL, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: snapURL.path)
            }
        }

        existing.updatedAt = now
        existing.project = project?.path
        existing.skills = byName.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        try writeLockfile(existing)
        return existing
    }

    public func unlockSkill(name: String? = nil) throws {
        guard var existing = loadLockfile() else {
            throw DockError("当前尚未创建版本锁文件。")
        }
        if let name, !name.isEmpty {
            let before = existing.skills.count
            existing.skills.removeAll { $0.name == name }
            guard existing.skills.count < before else {
                throw DockError("锁文件中未找到 Skill：\(name)")
            }
            existing.updatedAt = Date()
            try writeLockfile(existing)
            let snapURL = lockSnapshotURL(for: name)
            if snapURL.exists { try? fm.removeItem(at: snapURL) }
        } else {
            if lockfileURL.exists {
                try fm.removeItem(at: lockfileURL)
            }
            if lockSnapshotsDir.exists {
                try? fm.removeItem(at: lockSnapshotsDir)
            }
        }
    }

    func verifyLockfile(skills: [Skill]) -> LockStatus {
        guard let lockfile = loadLockfile() else {
            let items = skills.map { s -> SkillLockCheck in
                let primary = s.entries.first(where: { !$0.digest.isEmpty })
                return SkillLockCheck(
                    name: s.name,
                    state: "unlocked",
                    lockedDigest: nil,
                    currentDigest: primary?.digest,
                    lockedRevision: nil,
                    currentRevision: nil,
                    lockedVersion: nil,
                    currentVersion: primary?.version.isEmpty == true ? nil : primary?.version,
                    lockedAt: nil,
                    detail: "尚未建立版本锁基线"
                )
            }
            return LockStatus(
                path: lockfileURL.path,
                exists: false,
                updatedAt: nil,
                lockedCount: 0,
                driftedCount: 0,
                missingCount: 0,
                unlockedCount: items.count,
                items: items
            )
        }

        let lockedByName = Dictionary(uniqueKeysWithValues: lockfile.skills.map { ($0.name, $0) })
        let currentByName = Dictionary(uniqueKeysWithValues: skills.map { ($0.name, $0) })
        let allNames = Array(Set(lockedByName.keys).union(currentByName.keys))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        var items: [SkillLockCheck] = []
        var lockedCount = 0
        var driftedCount = 0
        var missingCount = 0
        var unlockedCount = 0

        for name in allNames {
            let locked = lockedByName[name]
            let current = currentByName[name]
            let primary = current?.entries.first(where: { !$0.digest.isEmpty })

            if let locked, current == nil {
                missingCount += 1
                items.append(SkillLockCheck(
                    name: name,
                    state: "missing",
                    lockedDigest: locked.skillDigest,
                    currentDigest: nil,
                    lockedRevision: locked.treeRevision,
                    currentRevision: nil,
                    lockedVersion: locked.version.isEmpty ? nil : locked.version,
                    currentVersion: nil,
                    lockedAt: locked.lockedAt,
                    detail: "已锁定的 Skill 在当前扫描目录中缺失（原路径：\(locked.realPath)）"
                ))
            } else if let locked, let primary {
                let sourceDir = URL(fileURLWithPath: primary.real).deletingLastPathComponent()
                let currentRev = (try? revision(of: sourceDir)) ?? "digest:\(primary.digest)"
                let sameRev = currentRev == locked.treeRevision
                let sameDigest = primary.digest == locked.skillDigest
                if sameRev && sameDigest {
                    lockedCount += 1
                    items.append(SkillLockCheck(
                        name: name,
                        state: "locked",
                        lockedDigest: locked.skillDigest,
                        currentDigest: primary.digest,
                        lockedRevision: locked.treeRevision,
                        currentRevision: currentRev,
                        lockedVersion: locked.version.isEmpty ? nil : locked.version,
                        currentVersion: primary.version.isEmpty ? nil : primary.version,
                        lockedAt: locked.lockedAt,
                        detail: "文件树与 SKILL.md 指纹与锁文件完全一致"
                    ))
                } else {
                    driftedCount += 1
                    let reason = !sameDigest ? "SKILL.md 内容已变化" : "Skill 目录附带文件或权限已变化"
                    items.append(SkillLockCheck(
                        name: name,
                        state: "drifted",
                        lockedDigest: locked.skillDigest,
                        currentDigest: primary.digest,
                        lockedRevision: locked.treeRevision,
                        currentRevision: currentRev,
                        lockedVersion: locked.version.isEmpty ? nil : locked.version,
                        currentVersion: primary.version.isEmpty ? nil : primary.version,
                        lockedAt: locked.lockedAt,
                        detail: "\(reason)，建议复检兼容性、更新锁基线或从操作记录回滚"
                    ))
                }
            } else if let locked {
                driftedCount += 1
                items.append(SkillLockCheck(
                    name: name,
                    state: "drifted",
                    lockedDigest: locked.skillDigest,
                    currentDigest: nil,
                    lockedRevision: locked.treeRevision,
                    currentRevision: nil,
                    lockedVersion: locked.version.isEmpty ? nil : locked.version,
                    currentVersion: nil,
                    lockedAt: locked.lockedAt,
                    detail: "Skill 入口存在但当前无法读取 SKILL.md"
                ))
            } else {
                unlockedCount += 1
                items.append(SkillLockCheck(
                    name: name,
                    state: "unlocked",
                    lockedDigest: nil,
                    currentDigest: primary?.digest,
                    lockedRevision: nil,
                    currentRevision: nil,
                    lockedVersion: nil,
                    currentVersion: primary?.version.isEmpty == true ? nil : primary?.version,
                    lockedAt: nil,
                    detail: "新增或未纳入锁文件的 Skill"
                ))
            }
        }

        return LockStatus(
            path: lockfileURL.path,
            exists: true,
            updatedAt: lockfile.updatedAt,
            lockedCount: lockedCount,
            driftedCount: driftedCount,
            missingCount: missingCount,
            unlockedCount: unlockedCount,
            items: items
        )
    }
}
