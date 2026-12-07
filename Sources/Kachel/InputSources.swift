import AppKit
import Carbon
import KachelCore

/// Keyboard layouts (input sources), like the menu bar's input menu: which
/// ones you've added in System Settings, which is on, and switching.
enum InputSources {
    struct Source: Equatable {
        var id: String
        var name: String
    }

    /// The layouts you can switch to, in System Settings' order.
    static func enabled() -> [Source] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
                      kTISPropertyInputSourceIsSelectCapable as String: true] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] else { return [] }
        return list.compactMap(source)
    }

    static func current() -> Source? {
        guard let s = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return source(s)
    }

    static func select(_ id: String) {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
              let s = list.first else { return }
        let r = TISSelectInputSource(s)
        Log.info("keyboard: switched to \(id)\(r == noErr ? "" : " failed (\(r))")")
    }

    /// Calls back when the layout changes (from here, ⌃Space or the menu bar)
    /// or the list of layouts does.
    static func observe(_ changed: @escaping () -> Void) -> [NSObjectProtocol] {
        let center = DistributedNotificationCenter.default()
        return [kTISNotifySelectedKeyboardInputSourceChanged, kTISNotifyEnabledKeyboardInputSourcesChanged].map {
            center.addObserver(forName: Notification.Name($0 as String), object: nil, queue: .main) { _ in changed() }
        }
    }

    static let settingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"

    private static func source(_ s: TISInputSource) -> Source? {
        guard let id = string(s, kTISPropertyInputSourceID) else { return nil }
        return Source(id: id, name: string(s, kTISPropertyLocalizedName) ?? id)
    }

    private static func string(_ s: TISInputSource, _ key: CFString) -> String? {
        guard let p = TISGetInputSourceProperty(s, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(p).takeUnretainedValue() as? String
    }
}
