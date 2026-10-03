import AppKit
import PDFKit
import QuickLookUI

// MARK: - Search panel (non-activating, always on top)

final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Result table (row-selecting context menu)

final class ResultTableView: NSTableView {
    var menuProvider: ((Int) -> NSMenu?)?
    /// Restores keyboard focus to the search field after interacting with a
    /// row — without this, clicking a result moves first responder into the
    /// table/preview and typing appears "dead" (user perceives a freeze).
    var restoreFocus: (() -> Void)?

    /// The search field must keep keyboard focus; the table only selects.
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        restoreFocus?()
    }

    override func rightMouseDown(with event: NSEvent) {
        let location = convert(event.locationInWindow, from: nil)
        let row = row(at: location)
        guard row >= 0 else { return }
        if selectedRow != row {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        if let menu = menuProvider?(row) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
        restoreFocus?()
    }
}

// MARK: - Root view with all layout

final class RootView: NSVisualEffectView {
    let magnifier = NSImageView()
    let field = NSTextField()
    let hint = NSTextField(labelWithString: "↑↓ seç  ↵ aç  ⇥ önizleme  sağ tık menü  esc kapat")
    let table = ResultTableView()
    let tableScroll = NSScrollView()
    let preview = PreviewContainer()
    let previewSeparator = NSView()
    let headerSeparator = NSView()
    let emptyLabel = NSTextField(labelWithString: "Sonuç yok")

    private var tableTrailingRoot: NSLayoutConstraint!
    private var tableTrailingPreview: NSLayoutConstraint!
    private var previewWidth: NSLayoutConstraint!

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true

        // Header
        magnifier.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        magnifier.contentTintColor = .secondaryLabelColor
        magnifier.translatesAutoresizingMaskIntoConstraints = false
        addSubview(magnifier)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 21, weight: .regular)
        field.placeholderString = "Uygulama, dosya veya komut ara…"
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)

        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .tertiaryLabelColor
        hint.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hint)

        headerSeparator.wantsLayer = true
        headerSeparator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        headerSeparator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerSeparator)

        // Results table
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = [.autoresizingMask]
        table.addTableColumn(column)
        table.style = .fullWidth
        table.headerView = nil
        table.rowHeight = 72
        table.intercellSpacing = NSSize(width: 0, height: 2)
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.restoreFocus = { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self.field)
        }

        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true
        tableScroll.autohidesScrollers = true
        tableScroll.borderType = .noBorder
        tableScroll.drawsBackground = false
        tableScroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tableScroll)

        // Preview
        previewSeparator.wantsLayer = true
        previewSeparator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        previewSeparator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(previewSeparator)

        preview.translatesAutoresizingMaskIntoConstraints = false
        addSubview(preview)

        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .tertiaryLabelColor
        emptyLabel.isHidden = true
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyLabel)

        // Constraints
        NSLayoutConstraint.activate([
            magnifier.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20),
            magnifier.topAnchor.constraint(equalTo: topAnchor, constant: 20),
            magnifier.widthAnchor.constraint(equalToConstant: 18),
            magnifier.heightAnchor.constraint(equalToConstant: 18),

            field.leadingAnchor.constraint(equalTo: magnifier.trailingAnchor, constant: 10),
            field.centerYAnchor.constraint(equalTo: magnifier.centerYAnchor),
            field.trailingAnchor.constraint(lessThanOrEqualTo: hint.leadingAnchor, constant: -14),
            field.heightAnchor.constraint(equalToConstant: 26),

            hint.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -20),
            hint.centerYAnchor.constraint(equalTo: magnifier.centerYAnchor),

            headerSeparator.topAnchor.constraint(equalTo: magnifier.bottomAnchor, constant: 20),
            headerSeparator.leadingAnchor.constraint(equalTo: leadingAnchor),
            headerSeparator.trailingAnchor.constraint(equalTo: trailingAnchor),
            headerSeparator.heightAnchor.constraint(equalToConstant: 1),

            tableScroll.topAnchor.constraint(equalTo: headerSeparator.bottomAnchor, constant: 8),
            tableScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            tableScroll.leadingAnchor.constraint(equalTo: leadingAnchor),

            previewSeparator.topAnchor.constraint(equalTo: tableScroll.topAnchor),
            previewSeparator.bottomAnchor.constraint(equalTo: bottomAnchor),
            previewSeparator.trailingAnchor.constraint(equalTo: preview.leadingAnchor),
            previewSeparator.widthAnchor.constraint(equalToConstant: 1),

            preview.topAnchor.constraint(equalTo: tableScroll.topAnchor),
            preview.bottomAnchor.constraint(equalTo: bottomAnchor),
            preview.trailingAnchor.constraint(equalTo: trailingAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: tableScroll.centerYAnchor),
        ])

        tableTrailingRoot = tableScroll.trailingAnchor.constraint(equalTo: trailingAnchor)
        tableTrailingPreview = tableScroll.trailingAnchor.constraint(equalTo: previewSeparator.leadingAnchor)
        previewWidth = preview.widthAnchor.constraint(equalToConstant: 560)

        setPreviewVisible(true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setPreviewVisible(_ visible: Bool) {
        if visible {
            tableTrailingRoot.isActive = false
            tableTrailingPreview.isActive = true
            previewWidth.isActive = true
            preview.isHidden = false
            previewSeparator.isHidden = false
        } else {
            previewWidth.isActive = false
            tableTrailingPreview.isActive = false
            tableTrailingRoot.isActive = true
            preview.isHidden = true
            previewSeparator.isHidden = true
        }
        layoutSubtreeIfNeeded()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        window?.makeFirstResponder(field)
    }
}

// MARK: - Result cell

/// Arama kelimelerini SARI arka planla vurgular (büyük/küçük harf ve aksan
/// farkları yok sayılır). `lineBreak` paragraf stiline YAZILDIĞI için uzun
/// metin kırpılır/sarılır ve satırların alt satıra taşıp birbirine
/// girmesini önler (attributed string, hücrenin lineBreakMode'unu yok sayar).
func highlightedText(
    _ text: String,
    query: String,
    font: NSFont,
    color: NSColor,
    lineBreak: NSLineBreakMode
) -> NSAttributedString {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = lineBreak
    let attr = NSMutableAttributedString(string: text, attributes: [
        .font: font,
        .foregroundColor: color,
        .paragraphStyle: style,
    ])
    // Tek harfli kelimeler her yerde geçtiği için gürültü olmasın.
    let words = query.split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
        .filter { $0.count >= 2 }
    guard !words.isEmpty else { return attr }

    let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    for word in words {
        var search = text.startIndex
        while let r = text.range(of: word, options: opts,
                                 range: search..<text.endIndex) {
            attr.addAttribute(
                .backgroundColor,
                value: NSColor.systemYellow,
                range: NSRange(r, in: text)
            )
            search = r.upperBound
        }
    }
    return attr
}

final class ResultCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("ResultCell")

    private let iconView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let kindLabel = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = ResultCellView.identifier

        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(iconView)

        titleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.maximumNumberOfLines = 1
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(titleLabel)

        subtitleLabel.font = .systemFont(ofSize: 10)
        subtitleLabel.textColor = .secondaryLabelColor
        subtitleLabel.lineBreakMode = .byTruncatingTail
        subtitleLabel.maximumNumberOfLines = 2
        subtitleLabel.cell?.wraps = true
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(subtitleLabel)

        kindLabel.font = .systemFont(ofSize: 9, weight: .semibold)
        kindLabel.textColor = .tertiaryLabelColor
        kindLabel.alignment = .left
        kindLabel.lineBreakMode = .byTruncatingTail
        kindLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(kindLabel)

        NSLayoutConstraint.activate([
            iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: 11),
            iconView.widthAnchor.constraint(equalToConstant: 24),
            iconView.heightAnchor.constraint(equalToConstant: 24),

            // Referanstaki gibi kart düzeni: tek satır başlık (ortadan kırpılır),
            // en fazla 2 satır snippet, altında tür satırı — hepsi 72pt satıra
            // sığar, satırlar birbirine girmez.
            titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 10),
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 3),
            subtitleLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

            kindLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            kindLabel.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 3),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(with item: SearchItem, query: String) {
        iconView.image = item.icon
        titleLabel.attributedStringValue = highlightedText(
            item.title, query: query,
            font: .systemFont(ofSize: 13, weight: .medium),
            color: .labelColor,
            lineBreak: .byTruncatingMiddle
        )
        subtitleLabel.attributedStringValue = highlightedText(
            item.subtitle, query: query,
            font: .systemFont(ofSize: 10),
            color: .secondaryLabelColor,
            lineBreak: .byTruncatingTail
        )
        kindLabel.stringValue = item.kind
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let emphasized = backgroundStyle == .emphasized
            iconView.contentTintColor = emphasized ? .white : .secondaryLabelColor
        }
    }
}

// MARK: - Preview pane (QuickLook + extracted, copyable text)

/// Görsel PDF önizlemede metin SEÇİLİP doğrudan kopyalanabilsin diye:
/// ⌘C (Düzenle menüsü) ve sağ tık → "Seçili Metni Kopyala" her durumda çalışır.
final class CopyablePDFView: PDFView {
    static let minScale: CGFloat = 0.25
    static let maxScale: CGFloat = 8

    /// Yakınlaştırır/uzaklaştırır; `anchor` (bu görünümün koordinatlarında,
    /// genelde fare imleci) altındaki nokta yerinde kalır.
    func zoom(by factor: CGFloat, at anchor: NSPoint? = nil) {
        let anchor = anchor ?? NSPoint(x: bounds.midX, y: bounds.midY)
        let newScale = min(max(scaleFactor * factor, Self.minScale), Self.maxScale)
        guard abs(newScale - scaleFactor) > 0.0001 else { return }
        let page = page(for: anchor, nearest: true)
        let pagePoint = page.map { convert(anchor, to: $0) }
        autoScales = false
        scaleFactor = newScale
        guard let page, let pagePoint,
              let clip = documentView?.enclosingScrollView?.contentView else { return }
        layoutDocumentView()
        let moved = convert(pagePoint, from: page)
        let a = clip.convert(moved, from: self)
        let b = clip.convert(anchor, from: self)
        var origin = clip.bounds.origin
        origin.x += a.x - b.x
        origin.y += a.y - b.y
        origin = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        clip.scroll(to: origin)
        clip.enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func copy(_ sender: Any?) {
        guard let s = currentSelection?.string, !s.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let s = currentSelection?.string, !s.isEmpty else { return nil }
        let menu = NSMenu()
        let item = NSMenuItem(
            title: "Seçili Metni Kopyala",
            action: #selector(copy(_:)),
            keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
        return menu
    }
}

/// NSObject wrapper so any URL can be handed to QLPreviewView.
final class PreviewItem: NSObject, QLPreviewItem {
    let url: URL
    init(_ url: URL) { self.url = url }
    var previewItemURL: URL? { url }
    var previewItemTitle: String? { url.lastPathComponent }
}

/// Selectable text view with Esc-to-close and a right-click copy menu
/// (the app has no main menu, so the default text menu would be empty).
final class PreviewTextView: NSTextView {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        if let onCancel { onCancel() } else { super.cancelOperation(sender) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        let copyItem = NSMenuItem(title: "Kopyala", action: Selector(("copy:")), keyEquivalent: "")
        let selectAllItem = NSMenuItem(
            title: "Tümünü Seç",
            action: Selector(("selectAll:")),
            keyEquivalent: ""
        )
        menu.addItem(copyItem)
        menu.addItem(selectAllItem)
        return menu
    }
}

final class PreviewContainer: NSView {
    private let qlView: QLPreviewView
    private let pdfView = CopyablePDFView()
    private let modeControl = NSSegmentedControl()
    private let copyButton = NSButton()
    private let contentSeparator = NSView()
    private let textScroll = NSScrollView()
    private let textView = PreviewTextView()
    private let placeholder = NSTextField(
        labelWithString: "Önizleme için bir öğe seçin\n(Tab ile aç/kapat)"
    )
    private let previewBusy = NSTextField(labelWithString: "Önizleme hazırlanıyor…")
    // Header — referanstaki gibi: başlık, yol, "Özgün dosyayı aç", klasör,
    // eşleşme sayacı (n / m) ve oklar
    private let headerStack = NSStackView()
    private let actionRow = NSStackView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let pathLabel = NSTextField(labelWithString: "")
    private let openButton = NSButton()
    private let folderButton = NSButton()
    private let matchLabel = NSTextField(labelWithString: "")
    private let prevButton = NSButton()
    private let nextButton = NSButton()
    // Yakınlaştırma: 🔍− | yüzde (tıkla → sığdır) | 🔍+ ; ⌘+tekerlek / sıkıştırma / ⌘+ ⌘− ⌘0
    private let zoomStack = NSStackView()
    private let zoomOutButton = NSButton()
    private let zoomInButton = NSButton()
    private let zoomResetButton = NSButton()
    private let zoomLabel = NSButton()
    private var zoomMonitor: Any?
    private var sourceURL: URL?
    private var pdfMatches: [PDFSelection] = []
    private var matchIndex = 0
    private var pendingTextScroll: NSRange?
    private var currentItem: PreviewItem?
    private var generation = 0
    private var copyableText: String?
    private var visualMode = true

    /// Which surface the visual area is currently showing — exactly one at a
    /// time (prevents the overlapping-preview mess).
    private enum Surface { case none, busy, pdf, ql }
    private var surface: Surface = .none

    /// Dedupe key (path|query) so repeated show() calls for the same
    /// item+query never restart a preview (rapid restarts stacked renders).
    private var lastPreviewKey: String?

    /// Called when Esc is pressed while the preview text has focus.
    var onCancel: (() -> Void)?

    override init(frame frameRect: NSRect) {
        qlView = QLPreviewView(frame: .zero, style: .normal)!
        super.init(frame: frameRect)

        // Header — dosya bilgisi + eylemler (referans arayüzdeki gibi)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.maximumNumberOfLines = 1

        pathLabel.font = .systemFont(ofSize: 10)
        pathLabel.textColor = .tertiaryLabelColor
        pathLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.maximumNumberOfLines = 1

        openButton.title = "Özgün dosyayı aç"
        openButton.image = NSImage(
            systemSymbolName: "arrow.up.forward.app", accessibilityDescription: nil
        )
        openButton.imagePosition = .imageLeading
        openButton.bezelStyle = .rounded
        openButton.controlSize = .small
        openButton.font = .systemFont(ofSize: 11)
        openButton.target = self
        openButton.action = #selector(openOriginal)

        folderButton.image = NSImage(
            systemSymbolName: "folder", accessibilityDescription: nil
        )
        folderButton.bezelStyle = .rounded
        folderButton.controlSize = .small
        folderButton.target = self
        folderButton.action = #selector(revealInFinder)
        folderButton.toolTip = "Finder'da göster"

        matchLabel.font = .systemFont(ofSize: 10)
        matchLabel.textColor = .secondaryLabelColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(NSLayoutConstraint.Priority(rawValue: 1),
                                         for: .horizontal)

        for (btn, symbol, tip, action) in [
            (prevButton, "chevron.up", "Önceki eşleşme", #selector(prevMatch)),
            (nextButton, "chevron.down", "Sonraki eşleşme", #selector(nextMatch)),
        ] {
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.target = self
            btn.action = action
            btn.toolTip = tip
        }

        actionRow.orientation = .horizontal
        actionRow.alignment = .centerY
        actionRow.spacing = 6
        actionRow.detachesHiddenViews = true
        actionRow.addArrangedSubview(openButton)
        actionRow.addArrangedSubview(folderButton)
        actionRow.addArrangedSubview(spacer)
        actionRow.addArrangedSubview(matchLabel)
        actionRow.addArrangedSubview(prevButton)
        actionRow.addArrangedSubview(nextButton)

        headerStack.orientation = .vertical
        headerStack.alignment = .width
        headerStack.spacing = 4
        headerStack.detachesHiddenViews = true
        headerStack.addArrangedSubview(titleLabel)
        headerStack.addArrangedSubview(pathLabel)
        headerStack.addArrangedSubview(actionRow)
        headerStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerStack)
        hideHeader() // dosya seçilene kadar başlık/gizli

        // Header: mode switch + copy button
        modeControl.segmentCount = 2
        modeControl.setLabel("Görsel", forSegment: 0)
        modeControl.setLabel("Metin", forSegment: 1)
        modeControl.trackingMode = .selectOne
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.controlSize = .small
        modeControl.font = .systemFont(ofSize: 11)
        modeControl.selectedSegment = 0
        modeControl.isHidden = true
        modeControl.translatesAutoresizingMaskIntoConstraints = false
        addSubview(modeControl)

        copyButton.title = "Kopyala"
        copyButton.bezelStyle = .rounded
        copyButton.controlSize = .small
        copyButton.target = self
        copyButton.action = #selector(copyAll)
        copyButton.isEnabled = false
        copyButton.isHidden = true
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(copyButton)

        for (btn, symbol, tip, action) in [
            (zoomOutButton, "minus.magnifyingglass", "Uzaklaştır (⌘−)", #selector(zoomOut)),
            (zoomInButton, "plus.magnifyingglass", "Yakınlaştır (⌘+)", #selector(zoomIn)),
            (zoomResetButton, "arrow.counterclockwise", "İlk boyuta dön (⌘0)", #selector(zoomToFit)),
        ] {
            btn.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            btn.bezelStyle = .rounded
            btn.controlSize = .small
            btn.target = self
            btn.action = action
            btn.toolTip = tip
        }
        zoomLabel.title = "100%"
        zoomLabel.isBordered = false
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        zoomLabel.contentTintColor = .secondaryLabelColor
        zoomLabel.target = self
        zoomLabel.action = #selector(zoomToFit)
        zoomLabel.toolTip = "Sığdır (⌘0) — ⌘ basılıyken fare tekerleğiyle de yakınlaştırılır"
        zoomLabel.widthAnchor.constraint(equalToConstant: 44).isActive = true
        zoomStack.orientation = .horizontal
        zoomStack.alignment = .centerY
        zoomStack.spacing = 2
        zoomStack.addArrangedSubview(zoomOutButton)
        zoomStack.addArrangedSubview(zoomLabel)
        zoomStack.addArrangedSubview(zoomInButton)
        zoomStack.addArrangedSubview(zoomResetButton)
        zoomStack.setCustomSpacing(6, after: zoomInButton)
        zoomStack.isHidden = true
        zoomStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(zoomStack)

        contentSeparator.wantsLayer = true
        contentSeparator.layer?.backgroundColor = NSColor.separatorColor.cgColor
        contentSeparator.translatesAutoresizingMaskIntoConstraints = false
        addSubview(contentSeparator)

        // Visual (QuickLook) mode — images, folders, anything that is not a PDF
        qlView.translatesAutoresizingMaskIntoConstraints = false
        qlView.autoresizesSubviews = true
        qlView.isHidden = true
        addSubview(qlView)

        // Visual PDF mode — our own viewer for PDFs & rendered documents:
        // no third-party QuickLook extensions, supports yellow highlights
        // and jumping straight to the matching page.
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.isHidden = true
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(pdfView)

        // Text mode — selectable & copyable
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 12.5)
        textView.textColor = .labelColor
        textView.backgroundColor = .clear
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        textView.onCancel = { [weak self] in self?.onCancel?() }

        textScroll.documentView = textView
        textScroll.allowsMagnification = true
        textScroll.minMagnification = 0.5
        textScroll.maxMagnification = 4
        textScroll.hasVerticalScroller = true
        textScroll.borderType = .noBorder
        textScroll.drawsBackground = false
        textScroll.translatesAutoresizingMaskIntoConstraints = false
        textScroll.isHidden = true
        addSubview(textScroll)

        placeholder.font = .systemFont(ofSize: 12)
        placeholder.textColor = .tertiaryLabelColor
        placeholder.alignment = .center
        placeholder.maximumNumberOfLines = 3
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)

        previewBusy.font = .systemFont(ofSize: 12)
        previewBusy.textColor = .tertiaryLabelColor
        previewBusy.alignment = .center
        previewBusy.isHidden = true
        previewBusy.translatesAutoresizingMaskIntoConstraints = false
        addSubview(previewBusy)

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            headerStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            headerStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            modeControl.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),
            modeControl.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),

            copyButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            copyButton.centerYAnchor.constraint(equalTo: modeControl.centerYAnchor),

            zoomStack.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -10),
            zoomStack.centerYAnchor.constraint(equalTo: modeControl.centerYAnchor),

            contentSeparator.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: 10),
            contentSeparator.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentSeparator.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentSeparator.heightAnchor.constraint(equalToConstant: 1),

            qlView.topAnchor.constraint(equalTo: contentSeparator.bottomAnchor, constant: 8),
            qlView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            qlView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            qlView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),

            pdfView.topAnchor.constraint(equalTo: contentSeparator.bottomAnchor, constant: 8),
            pdfView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            pdfView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            pdfView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),

            textScroll.topAnchor.constraint(equalTo: contentSeparator.bottomAnchor),
            textScroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            textScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor),

            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: contentSeparator.bottomAnchor, constant: 120),
            placeholder.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            placeholder.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),

            previewBusy.centerXAnchor.constraint(equalTo: centerXAnchor),
            previewBusy.centerYAnchor.constraint(equalTo: contentSeparator.bottomAnchor, constant: 120),
        ])

        NotificationCenter.default.addObserver(
            self, selector: #selector(zoomDidChange), name: .PDFViewScaleChanged, object: pdfView
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoomDidChange),
            name: NSScrollView.didEndLiveMagnifyNotification, object: textScroll
        )
        // ⌘+tekerlek ve trackpad sıkıştırması: PDF'in iç kaydırma alanı tekerlek
        // olaylarını kendisi tükettiği için önizleme düzeyinde yakalanır.
        zoomMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify]) { [weak self] event in
            guard let self, event.window === self.window, !self.isHiddenOrHasHiddenAncestor else { return event }
            let point = self.convert(event.locationInWindow, from: nil)
            let overPDF = !self.pdfView.isHidden && self.pdfView.frame.contains(point)
            let overText = !self.textScroll.isHidden && self.textScroll.frame.contains(point)
            guard overPDF || overText else { return event }
            let factor: CGFloat
            if event.type == .magnify {
                factor = 1 + event.magnification
            } else {
                guard event.modifierFlags.contains(.command) else { return event }
                var dy = event.scrollingDeltaY
                if event.isDirectionInvertedFromDevice { dy = -dy }
                guard dy != 0 else { return nil }
                factor = exp(dy * (event.hasPreciseScrollingDeltas ? 0.01 : 0.1))
            }
            self.zoom(by: factor, atWindowPoint: event.locationInWindow)
            return nil
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: - Zoom

    /// Önizlemede yakınlaştırılabilir bir yüzey (PDF ya da metin) görünüyor mu?
    var canZoom: Bool {
        !isHiddenOrHasHiddenAncestor && (!pdfView.isHidden || !textScroll.isHidden)
    }

    private func zoom(by factor: CGFloat, atWindowPoint windowPoint: NSPoint? = nil) {
        if !pdfView.isHidden {
            pdfView.zoom(by: factor, at: windowPoint.map { pdfView.convert($0, from: nil) })
        } else if !textScroll.isHidden {
            let target = min(max(textScroll.magnification * factor, textScroll.minMagnification),
                             textScroll.maxMagnification)
            let center = windowPoint.map { textView.convert($0, from: nil) }
                ?? NSPoint(x: textScroll.documentVisibleRect.midX, y: textScroll.documentVisibleRect.midY)
            textScroll.setMagnification(target, centeredAt: center)
        }
        updateZoomUI()
    }

    @objc func zoomIn() { guard canZoom else { return }; zoom(by: 1.25) }
    @objc func zoomOut() { guard canZoom else { return }; zoom(by: 0.8) }

    @objc func zoomToFit() {
        guard canZoom else { return }
        if !pdfView.isHidden { pdfView.autoScales = true } else { textScroll.magnification = 1 }
        updateZoomUI()
    }

    private func resetZoom() {
        pdfView.autoScales = true
        textScroll.magnification = 1
    }

    @objc private func zoomDidChange() { updateZoomUI() }

    private func updateZoomUI() {
        let pdfShown = !pdfView.isHidden, textShown = !textScroll.isHidden
        zoomStack.isHidden = modeControl.isHidden || !(pdfShown || textShown)
        guard !zoomStack.isHidden else { return }
        let scale = pdfShown ? pdfView.scaleFactor : textScroll.magnification
        zoomLabel.title = "\(Int((scale * 100).rounded()))%"
        let minS = pdfShown ? CopyablePDFView.minScale : textScroll.minMagnification
        let maxS = pdfShown ? CopyablePDFView.maxScale : textScroll.maxMagnification
        zoomOutButton.isEnabled = scale > minS + 0.001
        zoomInButton.isEnabled = scale < maxS - 0.001
        // İlk açılış boyutu: PDF'te pencereye sığdırma, metinde %100
        zoomResetButton.isEnabled = pdfShown ? !pdfView.autoScales : abs(textScroll.magnification - 1) > 0.001
    }

    func show(_ item: SearchItem?, query: String = "") {
        guard let item else {
            lastPreviewKey = nil
            return clear()
        }

        // Dedupe: same item + same query → never restart a preview. Rapid
        // restarts of QuickLook generation were stacking renders on screen.
        let existsURL = item.previewURL.map {
            FileManager.default.fileExists(atPath: $0.path)
        } ?? false
        let key = (existsURL ? item.previewURL!.path : item.title) + "|" + query
        guard key != lastPreviewKey else {
            DebugLog.p("preview.show: aynı öğe+arama — atlandı")
            return
        }
        lastPreviewKey = key
        resetZoom() // her yeni belge pencereye sığdırılmış açılır

        DebugLog.p("preview.show: giriş '\(item.title)' q='\(query)'")
        generation += 1
        let gen = generation
        copyableText = nil
        copyButton.isEnabled = false
        previewBusy.isHidden = true
        surface = .none

        // No file (action, calculator, web, shell results): show info as selectable text
        guard let url = item.previewURL, existsURL
        else {
            currentItem = nil
            qlView.previewItem = nil
            qlView.isHidden = true
            pdfView.isHidden = true
            modeControl.isHidden = true
            hideHeader()
            placeholder.isHidden = true
            textScroll.isHidden = false
            let info = "\(item.kind)\n\n\(item.title)\n\n\(item.subtitle)"
            textView.textStorage?.setAttributedString(highlightedText(
                info, query: query,
                font: .systemFont(ofSize: 12.5),
                color: .labelColor,
                lineBreak: .byWordWrapping
            ))
            copyableText = info
            copyButton.isHidden = false
            copyButton.isEnabled = true
            updateZoomUI()
            DebugLog.p("preview.show: bilgi metni gösterildi")
            return
        }

        currentItem = PreviewItem(url)
        setHeader(title: item.title, path: url.path)
        sourceURL = url
        placeholder.isHidden = true
        copyButton.isHidden = false
        modeControl.isHidden = false
        modeControl.selectedSegment = 0
        visualMode = true

        // Deterministic initial state: exactly the busy surface while a
        // document preview is being prepared, nothing else visible.
        textScroll.isHidden = true
        pdfView.isHidden = true
        qlView.isHidden = true

        let ext = url.pathExtension.lowercased()

        if ext == "pdf" {
            showPDF(url, query: query, gen: gen)
        } else if PreviewRenderer.isConvertible(url) {
            surface = .busy
            previewBusy.isHidden = false
            DebugLog.p("preview.show: PDF render kuyruğa alındı — \(url.lastPathComponent)")
            PreviewRenderer.renderPDF(url) { [weak self] pdf in
                guard let self, self.generation == gen else { return }
                if let pdf {
                    DebugLog.p("preview.show: render bitti → \(pdf.lastPathComponent)")
                    self.showPDF(pdf, query: query, gen: gen)
                    if self.visualMode { self.showVisual() }
                } else {
                    DebugLog.p("preview.show: render BAŞARISIZ — orijinal QL")
                    self.showQL(url)
                }
            }
        } else {
            showQL(url)
        }

        let preferText = TextExtractor.isTextPreferred(url)
        modeControl.setEnabled(true, forSegment: 0)
        modeControl.setEnabled(preferText, forSegment: 1)

        if preferText {
            // Default back to the original-looking visual preview; text is
            // extracted in the background so "Kopyala" works from either mode.
            modeControl.selectedSegment = 0
            textView.string = "Metin çıkarılıyor…"
            DebugLog.p("preview.show: extract kuyruğa alındı")
            TextExtractor.extract(url) { [weak self] text in
                guard let self, self.generation == gen else { return }
                DebugLog.p("preview.show: extract TAMAM, \(text?.count ?? -1) krk")
                if let text, !text.isEmpty {
                    self.copyableText = text
                    // Sınırlı pencere + SARI vurgu + ilk eşleşmeye kaydırma
                    self.applyTextDisplay(text, query: query, gen: gen)
                    self.copyButton.isEnabled = true
                } else {
                    // No extractable text — visual preview only
                    self.modeControl.setEnabled(false, forSegment: 1)
                    self.modeControl.selectedSegment = 0
                    self.showVisual()
                    self.copyButton.isEnabled = false
                    DebugLog.p("preview.show: metin yok — sadece görsel")
                }
            }
        } else {
            showVisual()
            copyButton.isEnabled = false
        }
        DebugLog.p("preview.show: bitti")
    }

    // MARK: - Header actions & match navigation

    private func setHeader(title: String, path: String) {
        titleLabel.stringValue = title
        pathLabel.stringValue = path
        titleLabel.isHidden = false
        pathLabel.isHidden = false
        actionRow.isHidden = false
        setMatchUI([])
    }

    private func hideHeader() {
        titleLabel.isHidden = true
        pathLabel.isHidden = true
        actionRow.isHidden = true
        sourceURL = nil
        pdfMatches = []
        matchIndex = 0
        pendingTextScroll = nil
    }

    private func setMatchUI(_ matches: [PDFSelection], index: Int = 0) {
        pdfMatches = matches
        matchIndex = index
        let has = !matches.isEmpty
        matchLabel.isHidden = !has
        prevButton.isHidden = !has
        nextButton.isHidden = !has
        if has { matchLabel.stringValue = "\(index + 1) / \(matches.count)" }
    }

    @objc private func openOriginal() {
        if let url = sourceURL { NSWorkspace.shared.open(url) }
    }

    @objc private func revealInFinder() {
        if let url = sourceURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    @objc private func prevMatch() { stepMatch(-1) }
    @objc private func nextMatch() { stepMatch(1) }

    private func stepMatch(_ delta: Int) {
        guard !pdfMatches.isEmpty else { return }
        matchIndex = (matchIndex + delta + pdfMatches.count) % pdfMatches.count
        let sel = pdfMatches[matchIndex]
        pdfView.currentSelection = sel // mavi imleç: buradasın
        pdfView.go(to: sel)
        matchLabel.stringValue = "\(matchIndex + 1) / \(pdfMatches.count)"
    }

    /// Metin modu: çok uzunsa aramanın etrafındaki pencereyi gösterir,
    /// kelime vurgularını sarı boyar ve ilk eşleşmeye kaydırır.
    /// "Kopyala" her zaman TAM metni (`copyableText`) kopyalamaya devam eder.
    private func applyTextDisplay(_ text: String, query: String, gen: Int) {
        var display = text
        if text.count > 15_000 {
            if !query.isEmpty, let r = Matching.focus(in: text, query: query) {
                let center = text.distance(from: text.startIndex, to: r.lowerBound)
                var startOffset = max(0, center - 7_000)
                startOffset = min(startOffset, max(0, text.count - 15_000))
                let startIdx = text.index(text.startIndex, offsetBy: startOffset)
                let endIdx = text.index(startIdx, offsetBy: 15_000,
                                        limitedBy: text.endIndex) ?? text.endIndex
                display = "…" + text[startIdx..<endIdx] + "…"
            } else {
                display = String(text.prefix(15_000))
                    + "\n\n… (görüntüleme kırpıldı — Kopyala tüm metni kopyalar)"
            }
        }
        let attr = highlightedText(display, query: query,
                                   font: .systemFont(ofSize: 12.5),
                                   color: .labelColor,
                                   lineBreak: .byWordWrapping)
        autoreleasepool {
            textView.textStorage?.setAttributedString(attr)
        }
        pendingTextScroll = nil
        if !query.isEmpty, let sr = Matching.focus(in: display, query: query) {
            pendingTextScroll = NSRange(sr, in: display)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == gen,
                      let ns = self.pendingTextScroll else { return }
                self.textView.scrollRangeToVisible(ns)
                DebugLog.p("preview.show: ilk eşleşmeye kaydırıldı")
            }
        }
        DebugLog.p("preview.show: textView vurgulu atandı")
    }

    /// Loads a PDF into the built-in viewer, paints every occurrence of the
    /// query yellow and scrolls to the first match (the page the user asked
    /// for). Never touches visibility — `showVisual()` decides that.
    private func showPDF(_ url: URL, query: String, gen: Int) {
        guard let doc = PDFDocument(url: url) else {
            DebugLog.p("preview.pdf: PDFDocument açılamadı — QL yedeği")
            showQL(url)
            return
        }
        currentItem = PreviewItem(url)
        pdfView.autoScales = true
        pdfView.document = doc
        surface = .pdf

        var firstSelection: PDFSelection?
        var fallbackPage: PDFPage?
        var found: [PDFSelection] = []
        var startIndex = 0
        if !query.isEmpty {
            // "Aynen yazdığım" ifadeyi bul: PDFKit düz metin aradığı için
            // doc'taki boşluk/tire farklarına karşı aday varyantlar dene
            // ("kelime1 kelime2" / "kelime1-kelime2"…; en fazla 5 kelime).
            let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            var candidates = [Matching.normalized(query)]
            if words.count > 1, words.count <= 5 {
                var combos = [words[0]]
                for w in words.dropFirst() {
                    combos = combos.flatMap { [$0 + " " + w, $0 + "-" + w] }
                }
                candidates = combos
            }

            for candidate in candidates where !candidate.isEmpty {
                found = doc.findString(
                    candidate,
                    withOptions: [.caseInsensitive, .diacriticInsensitive]
                )
                if !found.isEmpty { break }
            }

            // Kelimeler yan yana geçmiyorsa her kelime ayrı vurgulanır ve kelimelerin
            // en çok/en yakın geçtiği sayfaya atlanır.
            if found.isEmpty, Matching.isMultiWord(query) {
                var bestScore = -1.0
                for i in 0..<doc.pageCount where found.count < 3_000 {
                    guard let page = doc.page(at: i), let pageText = page.string, !pageText.isEmpty else { continue }
                    let relevance = Matching.relevance(in: pageText, query: query)
                    guard relevance.matchedMask != 0 else { continue }
                    var focusIndex: Int?
                    for range in relevance.ranges {
                        guard let selection = page.selection(for: range) else { continue }
                        if focusIndex == nil, let focus = relevance.focus, range.location >= focus.location { focusIndex = found.count }
                        found.append(selection)
                    }
                    let proximity = relevance.windowSpan.map { 1 / (1 + Double($0) / 200) } ?? 0
                    let score = 10 * Double(relevance.matchedMask.nonzeroBitCount) + (relevance.phrase == nil ? 0 : 20) + 5 * proximity
                    if score > bestScore, let focusIndex { bestScore = score; startIndex = focusIndex }
                }
            }
            DebugLog.p("preview.pdf: \(found.count) eşleşme — sarı vurgu")
            if found.indices.contains(startIndex) { firstSelection = found[startIndex] }
            for match in found {
                for page in match.pages {
                    let bounds = match.bounds(for: page)
                    guard !bounds.isEmpty else { continue }
                    let quad: [NSNumber] = [
                        bounds.minX, bounds.maxY, // top-left
                        bounds.maxX, bounds.maxY, // top-right
                        bounds.minX, bounds.minY, // bottom-left
                        bounds.maxX, bounds.minY, // bottom-right
                    ].map { NSNumber(value: Double($0)) }
                    let props: [PDFAnnotationKey: Any] = [.quadPoints: quad]
                    let ann = PDFAnnotation(
                        bounds: bounds,
                        forType: .highlight,
                        withProperties: props
                    )
                    ann.color = .systemYellow
                    page.addAnnotation(ann)
                }
            }

            // Yedek: PDFKit ifadeyi satır sonu/tire yüzünden bulamadıysa kendi
            // eşleştiricimizle hangi sayfada olduğunu bulup oraya atla.
            if firstSelection == nil, Matching.isMultiWord(query) {
                for i in 0..<doc.pageCount {
                    guard let page = doc.page(at: i),
                          let pageText = page.string,
                          Matching.range(in: pageText, query: query) != nil
                    else { continue }
                    fallbackPage = page
                    DebugLog.p("preview.pdf: sayfa \(i)'de bulundu (vurgusuz atla)")
                    break
                }
            }
        }

        // Eşleşme sayacı + oklar (referanstaki "1 / 1" gibi)
        setMatchUI(found, index: found.indices.contains(startIndex) ? startIndex : 0)
        if let firstSelection { pdfView.currentSelection = firstSelection }

        if visualMode {
            previewBusy.isHidden = true
            qlView.isHidden = true
            pdfView.isHidden = false
            textScroll.isHidden = true
            updateZoomUI()
            // Next run loop: layout is ready, jump to the matching page.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == gen else { return }
                if let match = firstSelection {
                    self.pdfView.go(to: match) // → eşleşmenin olduğu sayfa
                    DebugLog.p("preview.pdf: eşleşme sayfasına atlandı")
                } else if let page = fallbackPage {
                    self.pdfView.go(to: page) // → kendi eşleştiricimizle bulunan sayfa
                    DebugLog.p("preview.pdf: yedek sayfa atlaması")
                } else if doc.pageCount > 0, let page = doc.page(at: 0) {
                    self.pdfView.go(to: page)
                }
            }
        }
    }

    /// Non-PDF files (images, folders, media, …): system QuickLook.
    private func showQL(_ url: URL) {
        if (qlView.previewItem as? PreviewItem)?.url.path != url.path {
            qlView.previewItem = currentItem ?? PreviewItem(url)
        }
        surface = .ql
        setMatchUI([])
        DebugLog.p("preview.show: qlView öğesi — \(url.lastPathComponent)")
        guard visualMode else { return }
        previewBusy.isHidden = true
        pdfView.isHidden = true
        qlView.isHidden = false
        textScroll.isHidden = true
        updateZoomUI()
    }

    func clear() {
        generation += 1
        currentItem = nil
        hideHeader()
        surface = .none
        lastPreviewKey = nil
        qlView.previewItem = nil
        qlView.isHidden = true
        pdfView.isHidden = true
        textScroll.isHidden = true
        modeControl.isHidden = true
        copyButton.isHidden = true
        copyButton.isEnabled = false
        copyableText = nil
        textView.string = ""
        previewBusy.isHidden = true
        placeholder.isHidden = false
        updateZoomUI()
    }

    private func showText() {
        visualMode = false
        textScroll.isHidden = false
        pdfView.isHidden = true
        qlView.isHidden = true
        previewBusy.isHidden = true
        updateZoomUI()
        // Aranan ifadenin konumu görünür kalmalı
        if let ns = pendingTextScroll {
            DispatchQueue.main.async { [weak self] in
                self?.textView.scrollRangeToVisible(ns)
            }
        }
    }

    private func showVisual() {
        visualMode = true
        textScroll.isHidden = true
        previewBusy.isHidden = (surface != .busy)
        pdfView.isHidden = (surface != .pdf)
        qlView.isHidden = (surface != .ql)
        updateZoomUI()
    }

    @objc private func modeChanged() {
        if modeControl.selectedSegment == 0 {
            showVisual()
        } else {
            showText()
        }
    }

    @objc private func copyAll() {
        guard let text = copyableText, !text.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copyButton.title = "Kopyalandı ✓"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.copyButton.title = "Kopyala"
        }
    }
}
