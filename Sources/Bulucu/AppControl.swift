import AppKit

/// Open / close applications from the launcher's context menu.
enum AppControl {
    static func bundleIdentifier(of appURL: URL) -> String? {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plistURL) else { return nil }
        return dict["CFBundleIdentifier"] as? String
    }

    static func runningInstances(of appURL: URL) -> [NSRunningApplication] {
        guard let bid = bundleIdentifier(of: appURL) else { return [] }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bid)
    }

    static func isRunning(_ appURL: URL) -> Bool {
        !runningInstances(of: appURL).isEmpty
    }

    static func terminate(_ appURL: URL, force: Bool) {
        for app in runningInstances(of: appURL) {
            if force {
                _ = app.forceTerminate()
            } else {
                _ = app.terminate()
            }
        }
    }
}
