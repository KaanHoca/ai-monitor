## 2026-10-27 20:05
- **Yeni proje: `ai-monitor`, SwiftUI ile macOS (14+) menü çubuğu uygulaması** (Swift Package, `AIMonitor` executable, Swift 6 araçları ama Swift 5 dil modu). Yapay zeka servislerinin kullanım limitlerini izlemeyi hedefliyor.
- `Providers.swift` (~8 KB) sağlayıcı katmanı: Claude kullanımı için Keychain'deki Claude Code OAuth token'ı `security` komutuyla yalnızca okunuyor (yenilenmiyor, CLI oturumunu bozmamak için) ve Anthropic OAuth usage uç noktasından hesap düzeyinde limit pencereleri çekiliyor; süresi dolmuş token için kullanıcıya uyarı veriliyor.
- Diğer dosyalar: `Models.swift` (LimitWindow vb. modeller), `MonitorStore.swift` (durum/yenileme), `ActivityMonitor.swift` (yerel etkinlik takibi), `Shell.swift` (süreç çalıştırma yardımcısı), `Views.swift` (arayüz), `Dump.swift` (hata ayıklama çıktısı), `AIMonitorApp.swift` (giriş noktası).
- Yardımcılar: `prototype/probe.py` (sağlayıcı uç noktalarını denemek için Python prototipi) ve `scripts/build-app.sh` (.app paketi üretimi). `.project-context.md` yok; yorumlar dosya adı ve içeriğe dayanıyor, diff'te gömülü anahtar görülmedi (token Keychain'den okunuyor).


## 2026-11-04
- **Gemini API kredi kartı eklendi** (`GeminiBudget.swift`, panelde ayrı kart): AI Pro'nun aylık 10 $ kredisi için bu ay kullanılan, kalan ve bugünkü tutar TL olarak gösteriliyor. Google kalan krediyi API ile vermediği için Telefonumdaki-Ai'nin `logs/maliyet.jsonl` kayıtları toplanıyor (tahmini). Kur Telefonumdaki-Ai ile aynı (`.env` USD_TL, yoksa 49,84). Dönem her ayın 1'inde yenileniyor (`renewalDay`). Günlükte son kullanımdan sonra 402 / "prepayment credits are depleted" görülürse "Kredi bitti" rozeti çıkıyor. 30 sn'de bir yenileniyor, `--dump` çıktısına da eklendi.
