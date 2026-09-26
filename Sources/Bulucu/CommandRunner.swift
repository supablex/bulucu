import AppKit

/// Runs shell commands and shows their live output in a floating window,
/// so you never have to leave GoBar to execute something.
final class CommandRunner: NSObject {
    static let shared = CommandRunner()

    private var window: NSWindow?
    private var textView: NSTextView!
    private var process: Process?

    private override init() {
        super.init()
    }

    func run(_ command: String) {
        showWindow(command: command)

        textView.string = "$ \(command)\n\n"
        process?.terminate()

        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/zsh")
        task.arguments = ["-lc", command]
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            self?.append(text)
        }
        task.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            self?.append("\n[çıksı: \(proc.terminationStatus)]\n")
            DispatchQueue.main.async { self?.process = nil }
        }

        process = task
        do {
            try task.run()
        } catch {
            append("Hata: \(error.localizedDescription)\n")
        }
    }

    func terminateCurrent() {
        process?.terminate()
        process = nil
    }

    private func append(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.textView.string += text
            self.textView.scrollToEndOfDocument(nil)
        }
    }

    private func showWindow(command: String) {
        if window == nil {
            let scroll = NSScrollView()
            let tv = NSTextView()
            tv.isEditable = false
            tv.isSelectable = true
            tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            tv.textColor = .labelColor
            tv.backgroundColor = .clear
            tv.drawsBackground = false
            tv.textContainerInset = NSSize(width: 12, height: 12)
            tv.autoresizingMask = [.width]
            tv.isVerticallyResizable = true
            tv.isHorizontallyResizable = false
            tv.textContainer?.widthTracksTextView = true

            scroll.documentView = tv
            scroll.hasVerticalScroller = true
            scroll.borderType = .noBorder
            scroll.drawsBackground = false
            scroll.translatesAutoresizingMaskIntoConstraints = false

            let container = NSView()
            container.wantsLayer = true
            container.layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
            container.addSubview(scroll)
            NSLayoutConstraint.activate([
                scroll.topAnchor.constraint(equalTo: container.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ])

            textView = tv

            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 480),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "Komut Çıktısı"
            w.contentView = container
            w.center()
            w.isReleasedWhenClosed = false
            w.level = .floating
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.delegate = self
            window = w
        }
        window?.title = "Komut — \(command)"
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

extension CommandRunner: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        terminateCurrent()
    }
}
