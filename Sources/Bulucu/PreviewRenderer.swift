import Foundation
import CryptoKit

/// Renders office documents to PDF with headless LibreOffice so the visual
/// preview is produced by a native PDF view — never by third-party QuickLook
/// extensions (LibreOffice ships `org.libreoffice.script.quicklookpreview`,
/// which can stall and stack renders).
///
/// Speed design:
/// - Results are rendered to a **persistent disk cache** (keyed by
///   path + mtime), so reopening a document — even after an app restart —
///   skips LibreOffice entirely.
/// - Two independent serial queues (interactive / prefetch) each reuse their
///   own LibreOffice profile, so a click never waits behind background
///   warm-ups and concurrent conversions cannot fight over the profile lock.
enum PreviewRenderer {
    static let convertible: Set<String> = [
        "doc", "docx", "ppt", "pptx", "xls", "xlsx",
        "odt", "ods", "odp",
    ]

    private static let interactiveQueue = DispatchQueue(
        label: "bulucu.preview-render", qos: .userInitiated
    )
    private static let prefetchQueue = DispatchQueue(
        label: "bulucu.preview-prefetch", qos: .utility
    )
    private static let lock = NSLock()
    private static var cache: [String: URL] = [:]

    static func isConvertible(_ url: URL) -> Bool {
        convertible.contains(url.pathExtension.lowercased())
    }

    static func renderPDF(_ url: URL, completion: @escaping (URL?) -> Void) {
        interactiveQueue.async {
            let result = renderSync(url, profileDir: profileDir("profile-ui"))
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Sonuçlar gelirken ilk satırları arka planda ısıtır — kullanıcı tıkladığında
    /// önizleme hazır olsun. Ayrı kuyrukta çalıştığı için tıklamayı asla geciktirmez.
    static func prefetch(_ url: URL) {
        prefetchQueue.async {
            _ = renderSync(url, profileDir: profileDir("profile-pf"))
        }
    }

    // MARK: - Cache

    private static var cacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.gurayyilmaz.bulucu/preview", isDirectory: true)
    }

    private static func profileDir(_ name: String) -> URL {
        cacheDir.appendingPathComponent(name, isDirectory: true)
    }

    private static func cacheKey(_ url: URL) -> String {
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
        return "\(url.path)|\(mtime.timeIntervalSince1970)"
    }

    /// Stable across launches (unlike String.hashValue, which is randomized).
    private static func persistentPDF(_ key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return cacheDir.appendingPathComponent(hex + ".pdf")
    }

    // MARK: - Render

    private static func renderSync(_ url: URL, profileDir: URL) -> URL? {
        let fm = FileManager.default
        let key = cacheKey(url)

        // 1) Oturum önbelleği
        lock.lock()
        let hit = cache[key]
        lock.unlock()
        if let hit, fm.fileExists(atPath: hit.path) { return hit }

        // 2) Kalıcı disk önbelleği — yeniden başlatmalarda da anında açılır
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let dest = persistentPDF(key)
        if fm.fileExists(atPath: dest.path) {
            lock.lock()
            cache[key] = dest
            lock.unlock()
            DebugLog.p("preview.render: disk önbellek ISABET — \(url.lastPathComponent)")
            return dest
        }

        // 3) LibreOffice ile dönüştür (profil kuyruğa özel + yeniden kullanılır)
        guard let soffice = libreOfficePath() else { return nil }
        try? fm.createDirectory(at: profileDir, withIntermediateDirectories: true)
        let jobDir = fm.temporaryDirectory
            .appendingPathComponent("bulucu-preview", isDirectory: true)
            .appendingPathComponent(UUID().uuidString)
        try? fm.createDirectory(at: jobDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: jobDir) }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: soffice)
        p.arguments = [
            "--headless", "--norestore", "--invisible", "--nofirststartwizard",
            "-env:UserInstallation=file://\(profileDir.path)",
            "--convert-to", "pdf", "--outdir", jobDir.path, url.path,
        ]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }

        // Safety: never hang longer than 25 s
        let proc = p
        DispatchQueue.global().asyncAfter(deadline: .now() + 25) {
            if proc.isRunning { proc.terminate() }
        }
        p.waitUntilExit()

        let files = (try? fm.contentsOfDirectory(at: jobDir,
                                                 includingPropertiesForKeys: nil)) ?? []
        guard let pdf = files.first(where: {
            $0.pathExtension.lowercased() == "pdf"
        }) else { return nil }

        // Kalıcı önbelleğe taşı. İki kuyruk aynı dosyayı aynı anda bitirmiş
        // olabilir: biri kazanır, diğeri mevcut dosyayı kullanır.
        do {
            try? fm.removeItem(at: dest)
            try fm.moveItem(at: pdf, to: dest)
        } catch {
            guard fm.fileExists(atPath: dest.path) else { return nil }
        }

        lock.lock()
        if cache.count > 30 { cache.removeAll() }
        cache[key] = dest
        lock.unlock()
        DebugLog.p("preview.render: tamam → disk önbelleğe yazıldı — \(url.lastPathComponent)")
        return dest
    }

    private static func libreOfficePath() -> String? {
        let candidates = [
            "/Applications/LibreOffice.app/Contents/MacOS/soffice",
            "/Applications/OpenOffice.app/Contents/MacOS/soffice",
            "/Applications/NeoOffice.app/Contents/MacOS/NeoOffice",
            "/usr/local/bin/soffice",
            "/opt/homebrew/bin/soffice",
        ]
        return candidates.first {
            FileManager.default.fileExists(atPath: $0)
        }
    }
}
