import SwiftUI

import ServiceManagement

// MARK: - Menü çubuğu etiketi

/// Her araç için haftalık doluluğu gösteren renkli halka; çalışan aracın ortasında nokta yanar.
/// MenuBarExtra etiketi özel çizimleri tek renge çevirdiği için halkalar renkli bir görsele dönüştürülür.
struct MenuBarLabel: View {
    let store: MonitorStore

    var body: some View {
        Image(nsImage: renderedImage)
    }

    var renderedImage: NSImage {
        // Değerler burada (body içinde) okunmalı: ImageRenderer'ın içinde okunursa
        // Observation değişiklikleri izleyemez ve görsel ilk hâlinde donar.
        let values = Tool.allCases.map { tool in
            (tool, store.state(tool).weeklyPercent, store.state(tool).activity)
        }
        let rings = HStack(spacing: 5) {
            ForEach(values, id: \.0) { tool, percent, activity in
                Ring(percent: percent, color: tool.tint,
                     activity: activity, diameter: 16, lineWidth: 3)
            }
        }
        .padding(1)
        let r = ImageRenderer(content: rings)
        r.scale = NSScreen.main?.backingScaleFactor ?? 2
        let img = r.nsImage ?? NSImage()
        img.isTemplate = false
        return img
    }
}

struct Ring: View {
    let percent: Double?
    let color: Color
    let activity: Activity
    let diameter: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            // Çizgi çerçevenin içinde kalsın diye yarı kalınlık kadar içeri alınır.
            Circle().inset(by: lineWidth / 2).stroke(color.opacity(0.55), lineWidth: lineWidth)
            Circle().inset(by: lineWidth / 2)
                .trim(from: 0, to: min(percent ?? 0, 100) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if activity == .working || activity == .remote {
                Circle()
                    .fill(color.opacity(activity == .working ? 1 : 0.5))
                    .frame(width: diameter * 0.32, height: diameter * 0.32)
            }
        }
        .frame(width: diameter, height: diameter)
    }
}

extension Tool {
    var tint: Color {
        switch self {
        case .claude: Color(red: 0.96, green: 0.52, blue: 0.20)   // turuncu
        case .codex: Color(red: 0.30, green: 1.00, blue: 0.45)    // parlak yeşil
        case .agy: Color(red: 0.45, green: 0.85, blue: 1.00)      // açık mavi (mavi menü çubuğunda seçilsin)
        }
    }
}

// MARK: - Açılır panel

struct MonitorPanel: View {
    let store: MonitorStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Tool.allCases) { tool in
                    ToolCard(tool: tool, state: store.state(tool),
                             refreshing: store.refreshing.contains(tool))
                }
                GeminiCard(budget: store.gemini, error: store.geminiError)
                Divider()
                LoginItemToggle()
                HStack {
                    Button("Yenile") { store.refreshAll() }
                    Spacer()
                    Button("Çık") { NSApplication.shared.terminate(nil) }
                }
                .buttonStyle(.borderless)
                .font(.callout)
            }
            .padding(14)
            .frame(width: 320)
        }
    }
}

struct LoginItemToggle: View {
    @State private var enabled = SMAppService.mainApp.status == .enabled
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Oturum açılışında başlat", isOn: $enabled)
                .toggleStyle(.checkbox)
                .font(.callout)
                .onChange(of: enabled) { _, on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                        enabled = SMAppService.mainApp.status == .enabled
                    }
                }
            if let error { Text(error).font(.caption2).foregroundStyle(.orange) }
        }
    }
}

struct ToolCard: View {
    let tool: Tool
    let state: ToolState
    let refreshing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Ring(percent: state.weeklyPercent, color: tool.tint, activity: state.activity,
                     diameter: 14, lineWidth: 2.2)
                Text(tool.displayName).font(.headline)
                if refreshing { ProgressView().controlSize(.mini) }
                Spacer()
                ActivityBadge(activity: state.activity)
            }
            if let error = state.error, state.limits.isEmpty {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            ForEach(state.limits) { limit in
                LimitBar(limit: limit, tint: tool.tint)
            }
            footer
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var footer: some View {
        if let asOf = state.dataAsOf {
            let stale = tool == .codex && Date().timeIntervalSince(asOf) > 600
            HStack(spacing: 4) {
                if stale { Image(systemName: "clock.arrow.circlepath") }
                Text(tool == .codex ? "Son Codex kullanımı: \(relative(asOf))" : "Güncellendi: \(relative(asOf))")
                if let error = state.error, !state.limits.isEmpty {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help(error)
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Gemini API aylık kredisi: kullanılan ve kalan tutar (TL, tahmini).
struct GeminiCard: View {
    let budget: GeminiBudget?
    let error: String?

    static let tint = Color(red: 0.62, green: 0.55, blue: 1.00)   // mor-mavi

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "sparkle").foregroundStyle(Self.tint)
                Text("Gemini API").font(.headline)
                Spacer()
                if budget?.depleted == true {
                    Text("Kredi bitti").font(.caption.bold()).foregroundStyle(.red)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.red.opacity(0.15), in: Capsule())
                }
            }
            if let b = budget {
                let color: Color = b.usedPercent >= 90 ? .red : b.usedPercent >= 75 ? .orange : Self.tint
                HStack {
                    Text("Bu ay kullanılan").font(.caption)
                    Spacer()
                    Text(formatTL(b.usedTL)).font(.caption.bold()).monospacedDigit().foregroundStyle(color)
                }
                ProgressView(value: b.usedPercent, total: 100).tint(color)
                HStack {
                    Text("Kalan").font(.caption)
                    Spacer()
                    Text("\(formatTL(b.remainingTL)) / \(formatTL(b.creditTL))")
                        .font(.caption.bold()).monospacedDigit()
                }
                Text("Bugün: \(formatTL(b.todayTL)) · Bu ay \(b.callCount) görüşme · Yenilenme: \(countdown(to: b.periodEnd))")
                    .font(.caption2).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    Text("Tahmini · Son kullanım: \(b.lastUse.map(relative) ?? "yok")")
                    Spacer()
                    Link("AI Studio", destination: GeminiBudgetProvider.usageURL)
                }
                .font(.caption2).foregroundStyle(.secondary)
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct LimitBar: View {
    let limit: LimitWindow
    let tint: Color

    var body: some View {
        let pct = limit.effectivePercent
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(limit.label).font(.caption)
                Spacer()
                Text("%\(Int(pct.rounded()))").font(.caption.bold()).monospacedDigit()
                    .foregroundStyle(color(pct))
            }
            ProgressView(value: min(pct, 100), total: 100)
                .tint(color(pct))
            if let reset = limit.resetsAt, reset > Date() {
                Text("Yenilenme: \(countdown(to: reset))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func color(_ pct: Double) -> Color {
        pct >= 90 ? .red : pct >= 75 ? .orange : tint
    }
}

struct ActivityBadge: View {
    let activity: Activity

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(activity.label).font(.caption)
        }
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(color.opacity(0.15), in: Capsule())
    }

    private var color: Color {
        switch activity {
        case .off: .gray
        case .idle: .yellow
        case .working: .green
        case .remote: .purple
        }
    }
}

// MARK: - Biçimlendirme

func countdown(to date: Date) -> String {
    let secs = max(0, Int(date.timeIntervalSinceNow))
    let d = secs / 86400, h = secs % 86400 / 3600, m = secs % 3600 / 60
    if d > 0 { return "\(d)g \(h)s" }
    if h > 0 { return "\(h)s \(m)dk" }
    return "\(m)dk"
}

func relative(_ date: Date) -> String {
    let secs = Int(Date().timeIntervalSince(date))
    if secs < 60 { return "az önce" }
    if secs < 3600 { return "\(secs / 60) dk önce" }
    if secs < 86400 { return "\(secs / 3600) sa önce" }
    return "\(secs / 86400) gün önce"
}
