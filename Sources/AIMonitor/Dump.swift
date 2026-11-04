import AppKit

/// `AIMonitor --dump`: arayüz açmadan sağlayıcıları çalıştırıp sonucu yazar (doğrulama için).
@MainActor
enum Dump {
    static func runIfRequested(_ store: MonitorStore) {
        guard CommandLine.arguments.contains("--dump") else { return }
        Task {
            // Tüm araçlar ve etkinlik en az bir kez güncellensin.
            while Tool.allCases.contains(where: { store.state($0).limitsUpdatedAt == nil && store.state($0).error == nil }) {
                try? await Task.sleep(for: .milliseconds(300))
            }
            try? await Task.sleep(for: .seconds(4))
            for tool in Tool.allCases {
                let s = store.state(tool)
                print("\(tool.displayName) — \(s.activity.label) (süreç: \(s.processCount))")
                if let e = s.error { print("  HATA: \(e)") }
                for l in s.limits {
                    let reset = l.resetsAt.map { countdown(to: $0) } ?? "?"
                    print("  \(l.label): %\(Int(l.effectivePercent.rounded()))  yenilenme: \(reset)")
                }
                if let a = s.dataAsOf { print("  veri: \(relative(a))") }
            }
            if let b = store.gemini {
                print("Gemini API — kullanılan: \(formatTL(b.usedTL)) · kalan: \(formatTL(b.remainingTL)) / \(formatTL(b.creditTL))"
                      + " · bugün: \(formatTL(b.todayTL)) · \(b.callCount) görüşme · yenilenme: \(countdown(to: b.periodEnd))"
                      + (b.depleted ? " · KREDİ BİTTİ" : ""))
            } else if let e = store.geminiError { print("Gemini API — HATA: \(e)") }
            if let i = CommandLine.arguments.firstIndex(of: "--ring-png"), i + 1 < CommandLine.arguments.count,
               let tiff = MenuBarLabel(store: store).renderedImage.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
            }
            exit(0)
        }
    }
}
