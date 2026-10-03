import AppKit

/// Owns the launcher window: toggling, search flow, keyboard navigation and preview.
final class PanelController: NSObject, NSWindowDelegate, NSTableViewDataSource,
    NSTableViewDelegate, NSTextFieldDelegate
{
    private let panel: SearchPanel
    private let root = RootView()
    private let engine = SearchEngine()

    private var syncItems: [SearchItem] = []
    private var fileItems: [SearchItem] = []
    private var items: [SearchItem] = []
    private var searchID = 0
    private var pendingWork: DispatchWorkItem?
    private var clickMonitor: Any?
    private var escMonitor: Any?
    private var previewVisible = true

    private let panelSize = NSSize(width: 920, height: 560)

    override init() {
        panel = SearchPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        panel.contentView = root
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        root.field.delegate = self
        root.table.dataSource = self
        root.table.delegate = self
        root.table.doubleAction = #selector(rowDoubleClicked)
        root.table.target = self
        root.table.menuProvider = { [weak self] row in
            self?.contextMenu(for: row)
        }
        root.preview.onCancel = { [weak self] in
            self?.hide()
        }
        // Esc → panel kapansın: hangi kontrol odaktaysa (arama alanı, sonuç
        // listesi, PDF önizleme, metin, düğmeler) Esc pencereyi kapatır;
        // sadece fareyle başka yere tıklayınca değil.
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            if event.keyCode == 53 {
                self.hide()
                return nil // Esc'i yut
            }
            // ⌘+ / ⌘= / ⌘− / ⌘0 → önizlemeyi yakınlaştır / uzaklaştır / sığdır
            let mods = event.modifierFlags.intersection([.command, .option, .control])
            guard mods == .command, self.root.preview.canZoom else { return event }
            switch event.charactersIgnoringModifiers {
            case "+", "=": self.root.preview.zoomIn()
            case "-": self.root.preview.zoomOut()
            case "0": self.root.preview.zoomToFit()
            default: return event
            }
            return nil
        }
    }

    // MARK: - Toggle

    func toggle() {
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        DebugLog.p("show(): giriş")
        position()
        // Continue where the user left off: query, results, selection and preview stay as they were.
        let resuming = !root.field.stringValue.isEmpty && !items.isEmpty
        if !resuming {
            root.field.stringValue = ""
            syncItems = []
            fileItems = []
            refresh()
            root.preview.clear()
        }
        DebugLog.p("show(): panel öne geliyor")
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(root.field)
        if resuming, let editor = root.field.currentEditor() {
            editor.selectedRange = NSRange(location: (root.field.stringValue as NSString).length, length: 0)
        }
        DebugLog.p("show(): bitti")

        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
                [weak self] _ in
                self?.hide()
            }
        }
    }

    func hide() {
        panel.orderOut(nil)
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
    }

    var isVisible: Bool { panel.isVisible }

    private func position() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen else { return }
        let vf = screen.visibleFrame
        let rect = NSRect(
            x: vf.midX - panelSize.width / 2,
            y: vf.maxY - panelSize.height - vf.height * 0.18,
            width: panelSize.width,
            height: panelSize.height
        )
        panel.setFrame(rect, display: true)
    }

    // MARK: - Search flow

    private func refresh() {
        pendingWork?.cancel()
        let query = root.field.stringValue
        let work = DispatchWorkItem { [weak self] in
            self?.performSearch(query)
        }
        pendingWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (query.isEmpty ? 0 : 0.1), execute: work)
    }

    private func performSearch(_ query: String) {
        searchID += 1
        let id = searchID
        engine.search(query: query, onSync: { [weak self] sync in
            guard let self, self.root.field.stringValue == query, self.searchID == id else { return }
            self.syncItems = sync
            self.fileItems = []
            self.applyItems()
        }, onFiles: { [weak self] files in
            guard let self, self.root.field.stringValue == query, self.searchID == id else { return }
            self.fileItems = files
            self.applyItems()
        })
    }

    // İlk sonuçlar gelirken ofis belgesi önizlemlerini arka planda ısıtır:
    // kullanıcı satıra tıkladığında PDF çoktan hazır olmuş olur.
    private var prefetchWork: DispatchWorkItem?

    private func schedulePrefetch() {
        prefetchWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runPrefetch() }
        prefetchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    private func runPrefetch() {
        var queued = 0
        for (i, item) in items.enumerated() {
            guard queued < 3 else { break }
            guard i != root.table.selectedRow, // seçili satır zaten çevriliyor
                  let url = item.previewURL,
                  PreviewRenderer.isConvertible(url)
            else { continue }
            PreviewRenderer.prefetch(url)
            queued += 1
        }
        if queued > 0 { DebugLog.p("prefetch: \(queued) önizleme ısıtıldı") }
    }

    private func applyItems() {
        let t0 = Date()
        var merged = syncItems
        merged.append(contentsOf: fileItems)
        merged.sort { $0.score > $1.score }
        items = Array(merged.prefix(60))

        DebugLog.p("applyItems: \(items.count) öğe — reloadData")
        root.table.reloadData()
        DebugLog.p(String(format: "applyItems: reloadData %.0f ms",
                          Date().timeIntervalSince(t0) * 1000))
        if items.isEmpty {
            prefetchWork?.cancel()
            root.emptyLabel.isHidden = false
            root.preview.clear()
        } else {
            root.emptyLabel.isHidden = true
            let row = min(max(root.table.selectedRow, 0), items.count - 1)
            root.table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            root.table.scrollRowToVisible(row)
            updatePreview()
            schedulePrefetch()
        }
        DebugLog.p(String(format: "applyItems: bitti (%.0f ms)",
                          Date().timeIntervalSince(t0) * 1000))
    }

    private func updatePreview() {
        guard previewVisible else { return }
        let row = root.table.selectedRow
        if row >= 0 && row < items.count {
            DebugLog.p("updatePreview: row=\(row) '\(items[row].title)' → show()")
            root.preview.show(items[row], query: root.field.stringValue)
        } else {
            root.preview.clear()
        }
    }

    private func selectedRow() -> Int {
        let row = root.table.selectedRow
        return (row >= 0 && row < items.count) ? row : -1
    }

    private func moveSelection(_ delta: Int) {
        guard !items.isEmpty else { return }
        let current = max(root.table.selectedRow, 0)
        let next = min(max(current + delta, 0), items.count - 1)
        root.table.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        root.table.scrollRowToVisible(next)
    }

    private func runSelected(reveal: Bool = false) {
        let row = selectedRow()
        guard row >= 0 else { return }
        let item = items[row]
        hide()
        if reveal, let url = item.previewURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            item.action()
        }
    }

    @objc private func rowDoubleClicked() {
        guard panel.isVisible else { return }
        runSelected()
    }

    // MARK: - Context menu (right click)

    private var contextItem: SearchItem?

    private func contextMenu(for row: Int) -> NSMenu? {
        guard row >= 0, row < items.count else { return nil }
        let item = items[row]
        contextItem = item

        let menu = NSMenu()
        menu.autoenablesItems = false

        var entries: [NSMenuItem] = []

        entries.append(makeMenuItem("Aç", #selector(ctxOpen)))

        if let appURL = item.appURL {
            let running = AppControl.isRunning(appURL)
            let quit = makeMenuItem("Uygulamayı Kapat", #selector(ctxQuit))
            quit.isEnabled = running
            let force = makeMenuItem("Zorla Kapat", #selector(ctxForceQuit))
            force.isEnabled = running
            entries.append(quit)
            entries.append(force)
        }

        if item.previewURL != nil {
            entries.append(makeMenuItem("Finder'da Göster", #selector(ctxReveal)))
            entries.append(makeMenuItem("Yolu Kopyala", #selector(ctxCopyPath)))
        }

        entries.append(makeMenuItem("Sonucu Kopyala", #selector(ctxCopyTitle)))

        for (i, entry) in entries.enumerated() {
            if i > 0 { menu.addItem(.separator()) }
            menu.addItem(entry)
        }
        return menu
    }

    private func makeMenuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.isEnabled = true
        return item
    }

    private func copyToPasteboard(_ string: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
    }

    @objc private func ctxOpen() {
        guard let item = contextItem else { return }
        hide()
        item.action()
    }

    @objc private func ctxQuit() {
        guard let url = contextItem?.appURL else { return }
        AppControl.terminate(url, force: false)
    }

    @objc private func ctxForceQuit() {
        guard let url = contextItem?.appURL else { return }
        AppControl.terminate(url, force: true)
    }

    @objc private func ctxReveal() {
        guard let url = contextItem?.previewURL else { return }
        hide()
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func ctxCopyPath() {
        guard let url = contextItem?.previewURL else { return }
        copyToPasteboard(url.path)
    }

    @objc private func ctxCopyTitle() {
        guard let item = contextItem else { return }
        copyToPasteboard(item.title)
    }

    private func togglePreview() {
        previewVisible.toggle()
        root.setPreviewVisible(previewVisible)
        if previewVisible { updatePreview() }
        updateHint()
    }

    private func updateHint() {
        root.hint.stringValue = previewVisible
            ? "↑↓ seç  ↵ aç  ⇥ önizleme kapat  esc"
            : "↑↓ seç  ↵ aç  ⇥ önizleme aç  esc"
    }

    // MARK: - Text field

    func controlTextDidChange(_ obj: Notification) {
        refresh()
    }

    func textView(_ textView: NSTextView, doCommandBySelector commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(-1)
            return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(1)
            return true
        case #selector(NSResponder.pageUp(_:)):
            moveSelection(-8)
            return true
        case #selector(NSResponder.pageDown(_:)):
            moveSelection(8)
            return true
        case #selector(NSResponder.insertNewline(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
             #selector(NSResponder.insertLineBreak(_:)):
            let reveal = NSEvent.modifierFlags.contains(.command)
            runSelected(reveal: reveal)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            hide()
            return true
        case #selector(NSResponder.insertTab(_:)):
            togglePreview()
            return true
        case #selector(NSResponder.deleteToBeginningOfLine(_:)):
            if NSEvent.modifierFlags.contains(.command) {
                root.field.stringValue = ""
                refresh()
                return true
            }
            return false
        default:
            return false
        }
    }

    // MARK: - Table

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0, row < items.count else { return nil }
        let cell = ResultCellView()
        cell.configure(with: items[row], query: root.field.stringValue)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updatePreview()
    }

    // MARK: - Self test (BULUCU_SELFTEST=1)

    /// Programmatically performs the user scenario: open panel, type a query
    /// whose hit is only in file *contents*, then select the .odt row — i.e.
    /// exactly what a single click does — and afterwards fuzz-clicks every
    /// .odt row returned for a ".odt" name query, while the watchdog records
    /// stalls and auto-samples the main thread's stack.
    func runSelfTest() {
        DebugLog.p("selftest: başlatıldı")
        show()
        root.field.stringValue = "Eksamensoppgave"
        DebugLog.p("selftest: sorgu yazıldı (yalnızca içerikte var)")
        refresh()
        startSelfTestPing()

        var phase = 0
        var tries = 0
        var rowsToClick: [Int] = []
        var clickIndex = 0

        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            switch phase {
            case 0: // content-only hit: find and click the .odt row
                tries += 1
                if let idx = self.items.firstIndex(where: {
                    $0.title.lowercased().hasSuffix(".odt")
                }) {
                    DebugLog.p("selftest P1: .odt satırı row=\(idx) — tıklama taklidi")
                    self.root.table.selectRowIndexes(IndexSet(integer: idx),
                                                     byExtendingSelection: false)
                    DebugLog.p("selftest P1: show() döndü — firstResponder: "
                        + String(describing: self.panel.firstResponder))
                    phase = 1
                    tries = 0
                } else if tries >= 40 {
                    DebugLog.p("selftest P1: satır bulunamadı: \(self.items.prefix(6).map { $0.title })")
                    phase = 1
                    tries = 0
                }

            case 1: // let the preview sit for ~3 s, then switch query
                tries += 1
                if tries >= 6 {
                    self.root.field.stringValue = "odt"
                    self.refresh()
                    DebugLog.p("selftest P2: 'odt' sorgusu yazıldı — sonuçlar bekleniyor")
                    phase = 2
                    tries = 0
                }

            case 2: // wait for filename-matched .odt rows
                tries += 1
                let hits = self.items.indices.filter {
                    self.items[$0].title.lowercased().hasSuffix(".odt")
                }
                if !hits.isEmpty || tries >= 30 {
                    rowsToClick = Array(hits.prefix(15))
                    DebugLog.p("selftest P2: \(rowsToClick.count) odt satırı — fuzz tıklama")
                    phase = 3
                }

            case 3: // click one row per tick
                if clickIndex >= rowsToClick.count {
                    DebugLog.p("selftest: TÜM FAZLAR BİTTİ (stall yoksa gerçek fare etkileşiminde bakılacak)")
                    t.invalidate()
                    return
                }
                let r = rowsToClick[clickIndex]
                clickIndex += 1
                DebugLog.p("selftest P2: row=\(r) '\(self.items[r].title)' tıklanıyor")
                self.root.table.selectRowIndexes(IndexSet(integer: r),
                                                 byExtendingSelection: false)
                DebugLog.p("selftest P2: row=\(r) show() döndü")

            default:
                t.invalidate()
            }
        }
    }

    private func startSelfTestPing() {
        var n = 0
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { t in
            n += 1
            DebugLog.p("selftest: ana ping #\(n)")
            if n >= 240 { t.invalidate() }
        }
    }
}
