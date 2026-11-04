import Foundation

/// Gemini API aylık kredisinin (AI Pro: ayda 10 $) tahmini durumu.
/// Google kalan krediyi bir API ile vermiyor. Bu anahtarı yalnız Telefonumdaki-Ai kullandığı için
/// onun her görüşmeden sonra yazdığı `logs/maliyet.jsonl` kayıtları bu dönem için toplanıp krediden düşülür.
struct GeminiBudget: Equatable {
    var usedUSD: Double = 0
    var todayUSD: Double = 0
    var callCount = 0
    var lastUse: Date?
    var periodStart: Date
    var periodEnd: Date
    var usdToTL: Double
    /// Son kullanımdan sonra günlükte "kredi bitti" (402 / prepayment depleted) hatası görüldü.
    var depleted = false

    var creditTL: Double { GeminiBudgetProvider.monthlyCreditUSD * usdToTL }
    var usedTL: Double { usedUSD * usdToTL }
    var todayTL: Double { todayUSD * usdToTL }
    var remainingTL: Double { depleted ? 0 : max(0, creditTL - usedTL) }
    var usedPercent: Double { depleted ? 100 : min(100, usedTL / creditTL * 100) }
}

enum GeminiBudgetProvider {
    static let monthlyCreditUSD = 10.0
    /// Kredinin yenilendiği ay günü.
    static let renewalDay = 1
    static let root = "\(home)/Desktop/Projeler/Telefonumdaki-Ai"
    static let usageURL = URL(string: "https://aistudio.google.com/usage")!

    static func fetch(now: Date = Date()) throws -> GeminiBudget {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root) else { throw ProviderError("Telefonumdaki-Ai klasörü bulunamadı") }
        let cal = Calendar.current
        let (start, end) = period(containing: now, cal)
        var b = GeminiBudget(periodStart: start, periodEnd: end, usdToTL: usdToTL())

        let costFile = "\(root)/logs/maliyet.jsonl"
        if let text = try? String(contentsOfFile: costFile, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let usd = obj["usd"] as? Double,
                      let when = (obj["zaman"] as? String).flatMap(localFormatter.date(from:)),
                      when >= start, when < end else { continue }
                b.usedUSD += usd
                b.callCount += 1
                if cal.isDate(when, inSameDayAs: now) { b.todayUSD += usd }
                if b.lastUse.map({ when > $0 }) ?? true { b.lastUse = when }
            }
        }
        if let hit = lastDepletionError(since: start, now: now, cal), hit > (b.lastUse ?? .distantPast) {
            b.depleted = true
        }
        return b
    }

    /// `now`'u içeren kredi dönemi: [yenilenme günü 00:00, bir ay sonrası).
    static func period(containing now: Date, _ cal: Calendar) -> (Date, Date) {
        var c = cal.dateComponents([.year, .month], from: now)
        c.day = renewalDay
        var start = cal.date(from: c)!
        if start > now { start = cal.date(byAdding: .month, value: -1, to: start)! }
        return (start, cal.date(byAdding: .month, value: 1, to: start)!)
    }

    /// Telefonumdaki-Ai ile aynı kur: önce .env'deki USD_TL, yoksa asistan.py'deki varsayılan.
    private static func usdToTL() -> Double {
        let env = (try? String(contentsOfFile: "\(root)/.env", encoding: .utf8)) ?? ""
        for line in env.split(separator: "\n") where line.hasPrefix("USD_TL=") {
            if let v = Double(line.dropFirst("USD_TL=".count).trimmingCharacters(in: .whitespaces)) { return v }
        }
        return 49.84
    }

    /// Bu dönemin günlüklerinde kredi bitti hatasının en son görüldüğü an.
    /// (Düz 429 yalnızca hız sınırı da olabilir; o yüzden sadece açık ifadeler aranır.)
    private static func lastDepletionError(since start: Date, now: Date, _ cal: Calendar) -> Date? {
        let markers = ["prepayment credits are depleted", "Payment Required", " 402 ", "(402", "code: 402"]
        var day = cal.startOfDay(for: now)
        while day >= cal.startOfDay(for: start) {
            let name = dayFormatter.string(from: day)
            if let text = try? String(contentsOfFile: "\(root)/logs/\(name).txt", encoding: .utf8) {
                for line in text.split(separator: "\n").reversed() where markers.contains(where: line.contains) {
                    return localFormatter.date(from: "\(name)T\(line.prefix(8))") ?? day
                }
            }
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return nil
    }

    private static let localFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}

/// "1.234,56 ₺"
func formatTL(_ value: Double) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "tr_TR")
    f.numberStyle = .decimal
    f.minimumFractionDigits = 2
    f.maximumFractionDigits = 2
    return (f.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)) + " ₺"
}
