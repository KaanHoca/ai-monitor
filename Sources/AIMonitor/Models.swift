import Foundation

enum Tool: String, CaseIterable, Identifiable {
    case claude, codex, agy

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .agy: "Antigravity"
        }
    }

    /// `ps` çıktısındaki süreç adı.
    var processName: String { rawValue }
}

/// Tek bir kota penceresi (ör. Claude 5 saatlik, agy Gemini haftalık).
struct LimitWindow: Identifiable, Equatable {
    var id: String { label }
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    var isWeekly = false

    /// Yenilenme zamanı geçmişse pencere sıfırlanmış demektir.
    var effectivePercent: Double {
        if let resetsAt, resetsAt < Date() { return 0 }
        return usedPercent
    }
}

enum Activity: Equatable {
    case off            // süreç yok
    case idle           // süreç açık, dosya hareketi yok
    case working        // süreç açık ve oturum dosyasına yeni yazılmış
    case remote         // yerelde çalışmıyor ama kullanım artıyor (ör. Windows)

    var label: String {
        switch self {
        case .off: "Kapalı"
        case .idle: "Boşta"
        case .working: "Çalışıyor"
        case .remote: "Başka cihazda"
        }
    }
}

struct ToolState {
    var limits: [LimitWindow] = []
    var limitsUpdatedAt: Date?
    /// Verinin kaynağındaki tarih (Codex için son oturum dosyası).
    var dataAsOf: Date?
    var error: String?
    var activity: Activity = .off
    var processCount = 0

    /// Menü çubuğu halkası: haftalık doluluk. Birden çok haftalık grup varsa
    /// (agy: Gemini / Claude-GPT) hâlâ kullanılabilir olanı, yani en boşunu gösterir.
    var weeklyPercent: Double? {
        limits.filter(\.isWeekly).map(\.effectivePercent).min()
    }
}
