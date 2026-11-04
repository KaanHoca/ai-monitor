import Foundation
import Observation

@MainActor
@Observable
final class MonitorStore {
    private(set) var states: [Tool: ToolState] = Dictionary(uniqueKeysWithValues: Tool.allCases.map { ($0, ToolState()) })
    private(set) var refreshing: Set<Tool> = []
    private(set) var gemini: GeminiBudget?
    private(set) var geminiError: String?

    /// Kendi başlattığımız agy süreçleri; "agy çalışıyor" sayılmamalı.
    private var ownPIDs: Set<Int32> = []
    /// Claude 5 saatlik yüzdesinin son artış zamanı (uzak cihaz tespiti için).
    private var claudeLastIncrease: Date?

    // Yenileme aralıkları (sn)
    private let intervals: [Tool: TimeInterval] = [.claude: 60, .codex: 20, .agy: 300]
    private let activityInterval: TimeInterval = 3

    private var tasks: [Task<Void, Never>] = []

    init() {
        for tool in Tool.allCases {
            let interval = intervals[tool]!
            tasks.append(Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refresh(tool)
                    try? await Task.sleep(for: .seconds(interval))
                }
            })
        }
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshGemini()
                try? await Task.sleep(for: .seconds(30))
            }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                await self?.updateActivity()
                try? await Task.sleep(for: .seconds(self?.activityInterval ?? 3))
            }
        })
    }

    func state(_ tool: Tool) -> ToolState { states[tool] ?? ToolState() }

    func refreshAll() {
        for tool in Tool.allCases { Task { await refresh(tool) } }
        Task { await refreshGemini() }
    }

    func refreshGemini() async {
        do {
            let b = try await Task.detached { try GeminiBudgetProvider.fetch() }.value
            if b != gemini { gemini = b }
            geminiError = nil
        } catch {
            geminiError = error.localizedDescription
        }
    }

    func refresh(_ tool: Tool) async {
        guard !refreshing.contains(tool) else { return }
        refreshing.insert(tool)
        defer { refreshing.remove(tool) }

        var s = state(tool)
        do {
            switch tool {
            case .claude:
                let limits = try await ClaudeProvider.fetch()
                trackClaudeIncrease(old: s.limits, new: limits)
                s.limits = limits
                s.dataAsOf = Date()
            case .codex:
                let r = try await Task.detached { try CodexProvider.fetch() }.value
                s.limits = r.limits
                s.dataAsOf = r.asOf
            case .agy:
                s.limits = try await AgyProvider.fetch { [weak self] pid in
                    Task { @MainActor in self?.ownPIDs.insert(pid) }
                }
                s.dataAsOf = Date()
            }
            s.error = nil
            s.limitsUpdatedAt = Date()
        } catch {
            s.error = error.localizedDescription
        }
        states[tool] = s
        if tool == .agy { ownPIDs.removeAll() }
    }

    private func trackClaudeIncrease(old: [LimitWindow], new: [LimitWindow]) {
        guard let o = old.first(where: { $0.label == "5 saat" }),
              let n = new.first(where: { $0.label == "5 saat" }) else { return }
        if n.usedPercent > o.usedPercent { claudeLastIncrease = Date() }
    }

    private func updateActivity() async {
        let snap = await Task.detached { [ownPIDs] in
            await ActivityMonitor.snapshot(excludingPIDs: ownPIDs)
        }.value
        for tool in Tool.allCases {
            var s = state(tool)
            var a = ActivityMonitor.activity(for: tool, in: snap)
            // Yerelde Claude çalışmıyor ama kullanım son 3 dk'da arttıysa: başka cihaz.
            if tool == .claude, a != .working,
               let inc = claudeLastIncrease, Date().timeIntervalSince(inc) < 180 {
                a = .remote
            }
            s.activity = a
            s.processCount = snap.processCount[tool] ?? 0
            if states[tool]?.activity != s.activity || states[tool]?.processCount != s.processCount {
                states[tool] = s
            }
        }
    }
}
