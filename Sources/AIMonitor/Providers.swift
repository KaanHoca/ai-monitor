import Foundation

let home = FileManager.default.homeDirectoryForCurrentUser.path

struct ProviderError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// MARK: - Claude

/// Kullanım sunucudan gelir (hesap düzeyinde, Windows dahil).
/// Token Keychain'den sadece okunur, asla yenilenmez: yenilemek CLI oturumunu bozabilir.
enum ClaudeProvider {
    static func fetch() async throws -> [LimitWindow] {
        let r = try await Shell.run("/usr/bin/security",
                                    ["find-generic-password", "-s", "Claude Code-credentials", "-w"])
        guard r.status == 0,
              let json = try JSONSerialization.jsonObject(with: Data(r.stdout.utf8)) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String
        else { throw ProviderError("Keychain'de Claude token'ı bulunamadı") }

        if let exp = oauth["expiresAt"] as? Double, exp / 1000 < Date().timeIntervalSince1970 {
            throw ProviderError("Token süresi dolmuş — Mac'te `claude` bir kez açılmalı")
        }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("ai-monitor/0.1", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw ProviderError("Kullanım sorgusu başarısız (HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0))")
        }
        guard let body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderError("Beklenmeyen yanıt")
        }

        func window(_ key: String, _ label: String, weekly: Bool) -> LimitWindow? {
            guard let w = body[key] as? [String: Any], let pct = w["utilization"] as? Double else { return nil }
            return LimitWindow(label: label, usedPercent: pct, resetsAt: parseISO(w["resets_at"] as? String),
                               isWeekly: weekly)
        }
        return [window("five_hour", "5 saat", weekly: false), window("seven_day", "Haftalık", weekly: true)].compactMap { $0 }
    }
}

// MARK: - Codex

/// Limitler oturum dosyalarındaki `rate_limits` olaylarından okunur.
/// Tüm modeller tek havuzu paylaşır; yine de her `limit_id` ayrı gösterilir.
enum CodexProvider {
    static func fetch() throws -> (limits: [LimitWindow], asOf: Date) {
        let root = "\(home)/.codex/sessions"
        for file in newestFiles(under: root, suffix: ".jsonl", limit: 8) {
            let byID = rateLimits(in: file.path)
            if byID.isEmpty { continue }
            var result: [LimitWindow] = []
            for id in byID.keys.sorted() {
                let rl = byID[id]!
                let prefix = byID.count > 1 ? "\(id) · " : ""
                for (key, label) in [("primary", "5 saat"), ("secondary", "Haftalık")] {
                    guard let w = rl[key] as? [String: Any], let pct = w["used_percent"] as? Double else { continue }
                    let reset = (w["resets_at"] as? Double).map { Date(timeIntervalSince1970: $0) }
                    let mins = w["window_minutes"] as? Int
                    let name = mins.map { $0 >= 10080 ? "Haftalık" : $0 % 60 == 0 ? "\($0 / 60) saat" : "\($0) dk" } ?? label
                    result.append(LimitWindow(label: prefix + name, usedPercent: pct, resetsAt: reset,
                                              isWeekly: (mins ?? 0) >= 10080 || (mins == nil && key == "secondary")))
                }
            }
            return (result, file.modified)
        }
        throw ProviderError("Codex oturumlarında limit verisi yok")
    }

    /// Dosyanın son kısmındaki en güncel `rate_limits` kaydı, limit_id başına.
    private static func rateLimits(in path: String) -> [String: [String: Any]] {
        guard let text = readTail(path, bytes: 512 * 1024) else { return [:] }
        var out: [String: [String: Any]] = [:]
        for line in text.split(separator: "\n") where line.contains("\"rate_limits\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)),
                  let rl = findKey(obj, "rate_limits") as? [String: Any] else { continue }
            out[(rl["limit_id"] as? String) ?? "codex"] = rl
        }
        return out
    }
}

// MARK: - agy

/// agy'nin kendi `/quota` komutu: "Grup\tWeekly Limit Remaining\t79%\t2026-11-03T12:34:03Z"
enum AgyProvider {
    static let binary = "\(home)/.local/bin/agy"

    static func fetch(onStart: @escaping (Int32) -> Void) async throws -> [LimitWindow] {
        let r = try await Shell.run(binary, ["-p", "/quota", "--print-timeout", "30s"],
                                    timeout: 45, onStart: onStart)
        var out: [LimitWindow] = []
        for line in r.stdout.split(separator: "\n") {
            let cols = line.split(separator: "\t").map(String.init)
            guard cols.count == 4, cols[2].hasSuffix("%"),
                  let remaining = Double(cols[2].dropLast()) else { continue }
            let name = cols[0]
                .replacingOccurrences(of: " Models", with: "")
                .replacingOccurrences(of: " models", with: "")
            out.append(LimitWindow(label: "\(name) · haftalık", usedPercent: 100 - remaining,
                                   resetsAt: parseISO(cols[3]), isWeekly: true))
        }
        if out.isEmpty { throw ProviderError("agy /quota çıktısı okunamadı") }
        return out
    }
}

// MARK: - Yardımcılar

func parseISO(_ s: String?) -> Date? {
    guard let s else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = f.date(from: s) { return d }
    f.formatOptions = [.withInternetDateTime]
    return f.date(from: s)
}

func findKey(_ obj: Any, _ key: String) -> Any? {
    if let d = obj as? [String: Any] {
        if let v = d[key] { return v }
        for v in d.values { if let r = findKey(v, key) { return r } }
    } else if let a = obj as? [Any] {
        for v in a { if let r = findKey(v, key) { return r } }
    }
    return nil
}

func readTail(_ path: String, bytes: Int) -> String? {
    guard let h = FileHandle(forReadingAtPath: path) else { return nil }
    defer { try? h.close() }
    let size = (try? h.seekToEnd()) ?? 0
    try? h.seek(toOffset: size > UInt64(bytes) ? size - UInt64(bytes) : 0)
    guard let data = try? h.readToEnd() else { return nil }
    return String(decoding: data, as: UTF8.self)
}

struct FileInfo {
    let path: String
    let modified: Date
}

/// Bir klasör altındaki en yeni dosyalar (gizli klasörler dahil).
func newestFiles(under root: String, suffix: String, limit: Int,
                 nameContains: String? = nil) -> [FileInfo] {
    let url = URL(fileURLWithPath: root)
    guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey])
    else { return [] }
    var files: [FileInfo] = []
    for case let f as URL in e where f.path.hasSuffix(suffix) {
        if let n = nameContains, !f.lastPathComponent.contains(n) { continue }
        if let d = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
            files.append(FileInfo(path: f.path, modified: d))
        }
    }
    return Array(files.sorted { $0.modified > $1.modified }.prefix(limit))
}
