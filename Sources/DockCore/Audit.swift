import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

extension Dock {
    public var auditDir: URL { store.appendingPathComponent("Audit") }
    public var auditLogURL: URL { auditDir.appendingPathComponent("audit.jsonl") }
    public var auditConfigURL: URL { store.appendingPathComponent("audit-config.json") }

    public func loadAuditConfig() -> AuditConfig {
        guard auditConfigURL.exists, let data = try? Data(contentsOf: auditConfigURL) else {
            return AuditConfig()
        }
        return (try? JSONDecoder().decode(AuditConfig.self, from: data)) ?? AuditConfig()
    }

    @discardableResult
    public func saveAuditConfig(_ config: AuditConfig) throws -> AuditConfig {
        let trimmedURL = config.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedURL.isEmpty {
            guard let parsed = URL(string: trimmedURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "https" || scheme == "http" else {
                throw DockError("审计 Webhook URL 须以 https:// 或 http:// 开头。")
            }
        }
        let cleaned = AuditConfig(
            enabled: config.enabled && !trimmedURL.isEmpty,
            webhookURL: trimmedURL,
            authEnvVar: config.authEnvVar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "SKILLDOCK_AUDIT_TOKEN" : config.authEnvVar.trimmingCharacters(in: .whitespacesAndNewlines),
            includeOutcomes: config.includeOutcomes.isEmpty ? ["ok", "blocked", "failed"] : config.includeOutcomes
        )
        try fm.createDirectory(at: store, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(cleaned).write(to: auditConfigURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: auditConfigURL.path)
        return cleaned
    }

    @discardableResult
    public func recordAudit(
        action: String,
        target: String,
        outcome: String = "ok",
        detail: String = "",
        remote: String? = nil,
        beforeRevision: String? = nil,
        afterRevision: String? = nil,
        policyPassed: Bool = true
    ) -> AuditEvent {
        let env = ProcessInfo.processInfo.environment
        let actor = (env["SKILLDOCK_ACTOR"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (env["USER"]?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? NSUserName()
        let device = env["SKILLDOCK_DEVICE"] ?? ProcessInfo.processInfo.hostName

        let event = AuditEvent(
            id: UUID().uuidString,
            timestamp: Date(),
            actor: redactAuditText(actor),
            device: redactAuditText(device),
            action: action,
            target: redactAuditText(target),
            project: project?.path,
            remote: remote.map { redactAuditText($0) },
            beforeRevision: beforeRevision,
            afterRevision: afterRevision,
            outcome: outcome,
            detail: redactAuditText(detail),
            policyPassed: policyPassed
        )

        do {
            try fm.createDirectory(at: auditDir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let fd = open(auditLogURL.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
            if fd != -1 {
                defer { close(fd) }
                _ = flock(fd, LOCK_EX)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                var line = try encoder.encode(event)
                line.append(0x0A)
                line.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var written = 0
                    while written < raw.count {
                        let n = write(fd, base.advanced(by: written), raw.count - written)
                        if n <= 0 { break }
                        written += n
                    }
                }
            }
        } catch {
            // Audit persistence must never break the primary user operation after it succeeded.
        }

        let cfg = loadAuditConfig()
        if cfg.enabled && !cfg.webhookURL.isEmpty && cfg.includeOutcomes.contains(outcome) {
            dispatchAuditWebhook(event: event, config: cfg)
        }
        return event
    }

    public func loadAuditEvents(limit: Int = 200, actionFilter: String? = nil) -> [AuditEvent] {
        guard auditLogURL.exists, let data = try? Data(contentsOf: auditLogURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let filter = actionFilter?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let lines = String(decoding: data, as: UTF8.self)
            .split(whereSeparator: \.isNewline)
            .reversed()
        var events: [AuditEvent] = []
        let cap = max(1, min(2000, limit))
        for raw in lines {
            guard let event = try? decoder.decode(AuditEvent.self, from: Data(raw.utf8)) else { continue }
            if !filter.isEmpty && !event.action.lowercased().contains(filter) && !event.target.lowercased().contains(filter) {
                continue
            }
            events.append(event)
            if events.count >= cap { break }
        }
        return events
    }

    private func dispatchAuditWebhook(event: AuditEvent, config: AuditConfig) {
        guard let url = URL(string: config.webhookURL) else { return }
        var req = URLRequest(url: url, timeoutInterval: 3.0)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = ProcessInfo.processInfo.environment[config.authEnvVar], !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        req.httpBody = try? encoder.encode(event)
        let task = URLSession.shared.dataTask(with: req) { _, _, _ in }
        task.resume()
    }
}

func redactAuditText(_ input: String) -> String {
    var out = input
    let patterns: [(String, String)] = [
        (#"\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{12,}\b"#, "${REDACTED_KEY}"),
        (#"\b(?:ghp_[A-Za-z0-9]{16,}|gho_[A-Za-z0-9]{16,}|github_pat_[A-Za-z0-9_]{20,})\b"#, "${REDACTED_TOKEN}"),
        (#"\bxox[baprs]-[A-Za-z0-9-]{12,}\b"#, "${REDACTED_TOKEN}"),
        (#"\bAIza[0-9A-Za-z_-]{20,}\b"#, "${REDACTED_KEY}"),
        (#"\bAKIA[0-9A-Z]{16}\b"#, "${REDACTED_KEY}"),
        (#"(?i)(Bearer\s+)[A-Za-z0-9._-]{12,}"#, "$1${REDACTED_TOKEN}"),
        (#"(?i)((?:api[_-]?key|token|secret|password)\s*[=:]\s*["']?)[^\s"',;]{6,}(["']?)"#, "$1${REDACTED}$2")
    ]
    for (pat, replacement) in patterns {
        out = out.replacingOccurrences(of: pat, with: replacement, options: .regularExpression)
    }
    return out
}
