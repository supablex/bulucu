import Foundation

/// Debug-only tracing, enabled with `BULUCU_SELFTEST=1`.
/// Writes timestamped markers to stderr and watches the main thread for stalls.
enum DebugLog {
    static let enabled: Bool = {
        ProcessInfo.processInfo.environment["BULUCU_SELFTEST"] != nil
            || ProcessInfo.processInfo.environment["BULUCU_DEBUG"] != nil
    }()

    static let selfTest: Bool = {
        ProcessInfo.processInfo.environment["BULUCU_SELFTEST"] != nil
    }()

    private static let lock = NSLock()
    private static var lastBeat = Date()
    private static var stalledSince: Date?
    private static var sampleTaken = false
    private static var sampleNo = 0

    static func p(_ msg: String) {
        guard enabled else { return }
        let line = String(format: "[ST %8.3f] %@\n",
                          Date().timeIntervalSince1970, msg)
        FileHandle.standardError.write(Data(line.utf8))
        // Also append to a file so the log survives when launched from Finder.
        let path = (ProcessInfo.processInfo.environment["BULUCU_DEBUG_LOG"]
            ?? "/tmp/bulucu-debug.log")
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile()
            h.write(Data(line.utf8))
            try? h.close()
        } else {
            try? Data(line.utf8).write(to: URL(fileURLWithPath: path))
        }
    }

    /// Starts a main-thread heartbeat timer plus a background stall watcher.
    /// On the first stall it takes a `sample` of the process to capture the
    /// exact main-thread stack while the freeze is happening.
    static func startWatchdog() {
        guard enabled else { return }
        try? FileManager.default.removeItem(atPath:
            ProcessInfo.processInfo.environment["BULUCU_DEBUG_LOG"] ?? "/tmp/bulucu-debug.log")

        // Heartbeat: only fires if the main run loop is alive.
        _ = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            lock.lock(); lastBeat = Date(); lock.unlock()
        }

        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval: 0.4)
                lock.lock()
                let age = Date().timeIntervalSince(lastBeat)
                let since = stalledSince
                let taken = sampleTaken
                lock.unlock()

                if age > 2.5, since == nil {
                    lock.lock(); stalledSince = Date(); lock.unlock()
                    p("*** STALL: ana thread \(String(format: "%.1f", age)) sn'dir cevap vermiyor ***")
                    if !taken { takeSample() }
                } else if age <= 2.5, let since {
                    lock.lock(); stalledSince = nil; lock.unlock()
                    p("*** STALL bitti: \(String(format: "%.1f", Date().timeIntervalSince(since))) sn ***")
                }
            }
        }
    }

    /// Runs `/usr/bin/sample` on ourselves while stalled; results land in
    /// /tmp/bulucu-stall-N.txt.
    private static func takeSample() {
        lock.lock()
        guard !sampleTaken else { lock.unlock(); return }
        sampleTaken = true
        sampleNo += 1
        let n = sampleNo
        lock.unlock()

        let out = "/tmp/bulucu-stall-\(n).txt"
        p("sample başlatılıyor → \(out)")
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            proc.arguments = ["\(getpid())", "4", "-file", out]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
            DebugLog.p("sample tamamlandı: \(out)")
            DebugLog.lock.lock(); DebugLog.sampleTaken = false; DebugLog.lock.unlock()
        }
    }
}
