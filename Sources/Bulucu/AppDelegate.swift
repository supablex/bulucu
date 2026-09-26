import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panelController: PanelController!
    private var hotKey: HotKeyManager?
    private var statusItem: NSStatusItem!

    private var hotKeyBinding: String {
        let value = UserDefaults.standard.string(forKey: "HotKey") ?? ""
        return value.isEmpty ? "alt+d" : value
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        panelController = PanelController()
        setupHotKey()
        setupStatusItem()

        if DebugLog.enabled {
            DebugLog.startWatchdog()
        }
        if DebugLog.selfTest {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.panelController.runSelfTest()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Minimal "Düzenle" menüsü — ⌘C/⌘V/⌘X/⌘A/⌘Z kısayolları için.
    /// LSUIElement uygulamada menü çubuğu görünmez ama kısayollar bu menü
    /// üzerinden çalışır: arama alanında ve GÖRSEL PDF önizlemede seçili
    /// metin doğrudan kopyalanabilir (sağ tık menüsü de ekli).
    private func installEditMenu() {
        let editMenu = NSMenu(title: "Düzenle")
        editMenu.addItem(withTitle: "Geri Al",
                         action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Kes",
                         action: Selector(("cut:")), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Kopyala",
                         action: Selector(("copy:")), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Yapıştır",
                         action: Selector(("paste:")), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Tümünü Seç",
                         action: Selector(("selectAll:")), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Düzenle", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu
        let main = NSMenu()
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func setupHotKey() {
        hotKey = HotKeyManager(
            signature: 0x4742_4152, // "GBAR"
            id: 1,
            binding: hotKeyBinding
        ) { [weak self] in
            DispatchQueue.main.async {
                self?.panelController.toggle()
            }
        }
        if hotKey == nil {
            NSLog("Bulucu: hotkey kaydedilemedi: \(hotKeyBinding)")
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "command.circle",
                accessibilityDescription: "Bulucu"
            )
            image?.isTemplate = true
            button.image = image
        }

        let menu = NSMenu()
        let toggleItem = NSMenuItem(
            title: "Bulucu'yu Göster (\(hotKeyBinding))",
            action: #selector(toggleFromMenu),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Çıkış Yap",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu
    }
    @objc private func toggleFromMenu() {
        panelController.toggle()
    }
}
