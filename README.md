# Bulucu

SuperCmd mantığında, **native Swift (AppKit)** ile yazılmış hafif bir macOS launcher.
Electron değildir; tek binary, ~400 KB, Apple Silicon'de native çalışır.

## Özellikler

- **⌥D (Option+D)** ile her yerden çağırılır (global hotkey)
- **Her zaman en üstte**: `floating` seviye + `fullScreenAuxiliary` sayesinde fullscreen
  uygulamaların (Video, Oyun, Tam Ekran Pencereler) **üzerinde bile** görünür
- Uygulama açma (tüm `/Applications`, Sistem uygulamaları, `~/Applications`)
- **Sağ tık menüsü**: sonuca sağ tıkla → **Aç**, **Uygulamayı Kapat**, **Zorla Kapat**,
  Finder'da Göster, Yolu Kopyala, Sonucu Kopyala
- Dosya/klasör **adı + içeriği** araması — **yalnızca Masaüstü ve alt klasörleri**
  (Spotlight `NSMetadataQuery` üzerinden; `kMDItemTextContent` sadece sorgulanabilir
  olduğu için içerik eşleşmelerinde metin Bulucu tarafından dosyadan çıkarılır):
  Word (.doc/.docx), PowerPoint (.ppt/.pptx), LibreOffice Writer (.odt),
  PDF, RTF, HTML, düz metin ve kaynak kodları — eşleşen **snippet** sonuç satırında
- **Sonuç listesinde yalnızca Word, Writer, PDF ve PowerPoint dosyaları** görünür
  (.doc/.docx, .odt, .pdf, .ppt/.pptx) — klasör, görsel, sayfa vb. karışmaz
- **Sonuç satırlarında arama kelimeleri SARI vurgulanır** (başlık, snippet ve
  yolda; büyük/küçük harf ve aksan farkları yok sayılır)
- **Sonuç satırları kart düzeninde**: tek satır başlık (uzun dosya adı ortadan
  kırpılır), en fazla 2 satır snippet, altında tür satırı — satırlar asla
  birbirine girmez/üst üste binmez
- **Çok kelimeli dosya araması Google gibi çalışır**: kelimeler belgenin herhangi
  bir yerinde geçebilir (ör. `pankreatit behandling`: bir paragrafta “pankreatitt”,
  birkaç paragraf sonra “Behandling” geçen belge de bulunur). En ilgili sonuçlar
  önce gelir: önce tüm kelimeleri içeren belgeler; bunlar arasında kelimelerin yan
  yana (ifade olarak) veya birbirine yakın geçtiği belgeler öne çıkar. Kelimelerin
  yalnızca bir kısmını içerenler sonra gelir (nadir kelimeyi içeren daha üstte) ve
  tür satırında “Eksik: …” gösterilir. 3+ harfli kelimeler ve son kelime kelime başı
  olarak da eşleşir (`behandling` → `behandlingen`). Snippet ve önizleme, kelimelerin
  birlikte geçtiği yere odaklanır; PDF/özgün görünümde her kelime sarı vurgulanır
  ve en ilgili sayfaya atlanır. Uygulama/işlem sonuçlarında çok kelime yazıldığı
  gibi (bitişik) eşleşir
- **Önizleme paneli** (Tab ile aç/kapat):
  - **Başlık satırı**: dosya adı, tam yol, **Özgün dosyayı aç** ve klasör
    (Finder'da göster) düğmeleri; PDF eşleşmelerinde **n / m sayacı ve ↑↓ okları**
    ile eşleşmeler arasında gezinme
  - **Görsel** (varsayılan): dosya orijinalindeki hâliyle. Ofis belgeleri
    (.odt/.docx/.pptx/…) önce LibreOffice ile arka planda PDF'e dönüştürülür
    (~1 sn); **önizlemeler kalıcı disk önbelleğinde** tutulur — aynı dosya
    (uygulama yeniden başlatılsa bile) ikinci kez LibreOffice beklemeden
    açılır. Sonuçlar gelirken ilk satırlar arka planda **ön ısıtma (prefetch)**
    ile hazırlanır, tıkladığında hazır olur. **PDF'ler yerleşik PDF görüntüleyicide**
    açılır (üçüncü taraf QuickLook uzantısı kullanılmaz — üst üste binme/takılma
    olmaz). Arama ifadesi belgede **sarı vurgulanır** ve **eşleşmenin olduğu
    sayfaya doğrudan atlar**; görseller vb. için sistem QuickLook kullanılır.
    **PDF'de metin seçip doğrudan kopyalanabilir**: metni sürükle-seç → `⌘C`
    ya da sağ tık → **Seçili Metni Kopyala**
  - **Yakınlaştırma** (Görsel ve Metin modunda): **⌘ + fare tekerleği** imlecin
    olduğu noktaya yakınlaştırır/uzaklaştırır, trackpad'de **iki parmakla
    sıkıştırma** da çalışır; üst satırdaki **🔍− · yüzde · 🔍+ · ↺** düğmeleri
    ve **⌘+ / ⌘− / ⌘0** kısayolları. ↺ (ya da yüzdeye tıklama / ⌘0) belgeyi ilk
    açıldığı boyuta (pencereye sığdır; metinde %100) döndürür. Her yeni belge
    ilk boyutunda açılır
  - **Metin**: çıkarılan metin — arama kelimeleri **sarı vurgulu**, görüntüleme
    penceresi **ilk eşleşmenin etrafına** ortalanır ve otomatik kaydırılır;
    seçilebilir, `⌘C` ile kopyalanabilir
  - **Kopyala** düğmesi: metni doğrudan panoya alır (`Görsel` modda da çalışır)
  - Sonuç satırına tıkladıktan sonra **yazmaya devam edebilirsin** (odak
    arama alanında kalır; ↵/Esc/↑↓ her zaman çalışır)
- Metin çıkarma zinciri: PDFKit → `unzip`+XML (OOXML/OpenDocument) → `textutil`
  → düz okuma → LibreOffice (`--convert-to pdf`, kurulu ise; eski .ppt/.xls için)
- **Büyük/dosya güvenliği**: içerik çıkarmaları arka planda, 4 MB ile sınırlı;
  sonuç işlemenin tamamı ana thread dışında; önizlemede görüntülenen metin en fazla
  15.000 karakter (düzenleme anlık kalır), **Kopyala** ise en fazla 300.000 karakterlik
  tam metni panoya alır
- Shell komutu çalıştırma: `>` ile başlasın ya da doğrudan yaz, canlı çıktı penceresi
- Hesap makinesi (`12*4+3` → sonuç, ↵ ile panoya kopyalar)
- Doğrudan yol tarifı: `/Users/...` veya `~/...` yazınca klasör içeriğini listeler
- Web'de arama
- Sistem işlemleri: Ekran kilidi, Uyku, Çöp kutusu boşalt, Bulucu'yu Kapat
- Menü çubuğu ikonu (arkada durur, Dock'ta görünmez — `LSUIElement`)

## Kurulum

```bash
./build.sh install     # derler ve /Applications/Bulucu.app olarak kurar
```

Ya da `./build.sh` deyip oluşan `Bulucu.app`'ı kendin `/Applications` klasörüne sürükle,
çift tıkla.

Xcode Command Line Tools gereklidir (`xcode-select --install`).

## Kullanım

| Tuş | İşlev |
|---|---|
| `⌥D` | Bulucu'yu göster/gizle |
| `↑` / `↓` | Sonuçlar arasında gez |
| `↵` | Seçili öğeyi aç |
| `⌘↵` | Finder'da göster |
| `⇥` | Önizleme panelini aç/kapat |
| `esc` | Kapat — tekrar açınca arama, sonuçlar, seçili satır ve önizleme kaldığın yerden devam eder (`⌘⌫` aramayı temizler) |
| **Sağ tık** | Aç / Uygulamayı Kapat / Zorla Kapat / Finder'da Göster / Yolu Kopyala |
| Önizlemede **Kopyala** | Dosyanın metnini panoya kopyala (Görsel modda da) |
| PDF'de **sürükle-seç + ⌘C** | Seçili metni doğrudan kopyala (sağ tık menüsü de var) |
| Önizlemede **↑ ↓** (n / m) | PDF'deki eşleşmeler arasında gezin |
| Önizlemede `Metin` + `⌘C` | Metinden parça seçip kopyala |
| Çift tık | Seçili öğeyi aç |
| Menü çubuğu ikonu | Göster / Çıkış |

`>` yazarak doğrudan komut moduna geçebilirsin: `> ls -la`

## Hotkey değiştirme

Varsayılan `⌥D`. Değiştirmek için (örnek olarak `⌥Space`):

```bash
defaults write com.gurayyilmaz.bulucu HotKey "alt+space"
killall Bulucu && open /Applications/Bulucu.app
```

Varsayılana dönmek için:

```bash
defaults delete com.gurayyilmaz.bulucu HotKey
```

Desteklenen modifier'lar: `cmd`, `alt`/`option`, `shift`, `ctrl`;
tuşlar: `space`, `tab`, `return`, `a`–`z`, `0`–`9`, `f1`–`f20`.

## İzinler

- **Global hotkey için izin gerekmez** (Carbon `RegisterEventHotKey` kullanılır;
  Accessibility / Input Monitoring istemez).
- Dosya arama Spotlight üzerinden çalışır (dosya adı **ve içeriği**); ilk aramadan
  birkaç saniye sonra sonuçlar hızlanır (Spotlight indeksi).
  Not: İçerik aramasının çalışması için Spotlight'in dosyayı indexlemiş olması
  gerekir (`mdfind "kelime"` ile test edebilirsin).
- "Uyku" ve "Çöp kutusu" işlemleri ilk kullanımda macOS'un
  **Automation (osascript)** izni isteyecektir — onaylaman yeterli.
