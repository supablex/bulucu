import AppKit
import Carbon.HIToolbox

/// Parses strings like "alt+space", "cmd+shift+p" into Carbon key codes / modifiers.
enum HotKey {
    static func parse(_ string: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        var mods: UInt32 = 0
        var key: UInt32?
        for raw in string.split(separator: "+") {
            let part = raw.trimmingCharacters(in: .whitespaces).lowercased()
            switch part {
            case "cmd", "command", "⌘":
                mods |= UInt32(cmdKey)
            case "alt", "option", "opt", "⌥":
                mods |= UInt32(optionKey)
            case "shift", "⇧":
                mods |= UInt32(shiftKey)
            case "ctrl", "control", "⌃":
                mods |= UInt32(controlKey)
            default:
                if let k = keyCode(for: part) { key = k }
            }
        }
        guard let key else { return nil }
        return (key, mods)
    }

    private static func keyCode(for token: String) -> UInt32? {
        if token.count == 1, let ch = token.unicodeScalars.first {
            let map: [Character: UInt32] = [
                "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
                "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
                "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22,
                "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
                "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37,
                "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44,
                "n": 45, "m": 46, ".": 47, "`": 50,
            ]
            _ = ch
            if let code = map[Character(ch)] { return code }
        }
        switch token {
        case "space": return UInt32(kVK_Space)
        case "tab": return UInt32(kVK_Tab)
        case "return", "enter": return UInt32(kVK_Return)
        case "escape", "esc": return UInt32(kVK_Escape)
        case "delete", "backspace": return UInt32(kVK_Delete)
        default: break
        }
        if token.first == "f", let n = Int(token.dropFirst()), (1...20).contains(n) {
            let fKeys: [UInt32] = [
                UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4),
                UInt32(kVK_F5), UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8),
                UInt32(kVK_F9), UInt32(kVK_F10), UInt32(kVK_F11), UInt32(kVK_F12),
                UInt32(kVK_F13), UInt32(kVK_F14), UInt32(kVK_F15), UInt32(kVK_F16),
                UInt32(kVK_F17), UInt32(kVK_F18), UInt32(kVK_F19), UInt32(kVK_F20),
            ]
            return fKeys[n - 1]
        }
        return nil
    }
}

/// Registers a system-wide hotkey using the Carbon Event Manager.
/// This does NOT require Accessibility or Input Monitoring permissions.
final class HotKeyManager {
    private final class CallbackBox {
        let callback: () -> Void
        init(_ cb: @escaping () -> Void) { callback = cb }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private let box: CallbackBox

    init?(signature: OSType, id: UInt32, binding: String, callback: @escaping () -> Void) {
        guard let combo = HotKey.parse(binding) else { return nil }
        box = CallbackBox(callback)

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(box).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData -> OSStatus in
                guard let userData else { return noErr }
                let box = Unmanaged<CallbackBox>.fromOpaque(userData).takeUnretainedValue()
                box.callback()
                return noErr
            },
            1, &eventType, userData, &eventHandler
        )
        guard installStatus == noErr else { return nil }

        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        let status = RegisterEventHotKey(
            combo.keyCode, combo.modifiers, hotKeyID,
            GetApplicationEventTarget(), 0, &hotKeyRef
        )
        guard status == noErr else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
}
