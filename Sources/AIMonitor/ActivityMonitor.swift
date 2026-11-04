import Foundation

/// "Şu an kim çalışıyor?" — süreç varlığı + oturum dosyasına son yazma zamanı.
enum ActivityMonitor {
    /// Oturum dosyasına bu kadar saniye içinde yazıldıysa "çalışıyor" sayılır.
    static let activeWindow: TimeInterval = 15

    struct Snapshot {
        var processCount: [Tool: Int] = [:]
        var lastWrite: [Tool: Date] = [:]
    }

    static func snapshot(excludingPIDs excluded: Set<Int32>) async -> Snapshot {
        var s = Snapshot()
        if let r = try? await Shell.run("/bin/ps", ["-axo", "pid=,comm="], timeout: 5) {
            for line in r.stdout.split(separator: "\n") {
                let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                guard parts.count == 2, let pid = Int32(parts[0]), !excluded.contains(pid) else { continue }
                let name = (String(parts[1]) as NSString).lastPathComponent
                if let tool = Tool.allCases.first(where: { $0.processName == name }) {
                    s.processCount[tool, default: 0] += 1
                }
            }
        }
        for tool in Tool.allCases {
            s.lastWrite[tool] = lastWrite(for: tool)
        }
        return s
    }

    static func activity(for tool: Tool, in s: Snapshot) -> Activity {
        let count = s.processCount[tool] ?? 0
        guard count > 0 else { return .off }
        if let w = s.lastWrite[tool], Date().timeIntervalSince(w) < activeWindow { return .working }
        return .idle
    }

    private static func lastWrite(for tool: Tool) -> Date? {
        switch tool {
        case .claude:
            newestFiles(under: "\(home)/.claude/projects", suffix: ".jsonl", limit: 1).first?.modified
        case .codex:
            // Gece yarısını geçen oturumlar dünkü klasöre yazmaya devam eder.
            [0, -1].compactMap { offset in
                newestFiles(under: "\(home)/.codex/sessions/\(dayPath(offset))", suffix: ".jsonl", limit: 1).first?.modified
            }.max()
        case .agy:
            newestFiles(under: "\(home)/.gemini/antigravity-cli/brain", suffix: ".jsonl", limit: 1,
                        nameContains: "transcript").first?.modified
        }
    }

    /// Codex oturumları YYYY/MM/DD altında; bugünü ve dünü taramak yeterli.
    private static func dayPath(_ offset: Int) -> String {
        let day = Calendar.current.date(byAdding: .day, value: offset, to: Date())!
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d/%02d/%02d", c.year!, c.month!, c.day!)
    }
}
