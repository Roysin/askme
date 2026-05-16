import Carbon
import Cocoa

final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private let eventHandler: () -> Void

    // ⌥Tab: optionKey (0x000800) + kVK_Tab (0x30)
    private let keyCode: UInt32 = 0x30
    private let modifiers: UInt32 = UInt32(optionKey)

    init(eventHandler: @escaping () -> Void) {
        self.eventHandler = eventHandler
        installEventHandler()
    }

    deinit {
        unregister()
    }

    func register() -> Bool {
        guard hotKeyRef == nil else { return true }
        let id = EventHotKeyID(signature: 0x414D4B45, id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetEventDispatcherTarget(), 0, &hotKeyRef)
        return status == noErr
    }

    func unregister() {
        guard let ref = hotKeyRef else { return }
        UnregisterEventHotKey(ref)
        hotKeyRef = nil
    }

    private func installEventHandler() {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetEventDispatcherTarget(),
            { (_, _, userData) -> OSStatus in
                guard let userData = userData else { return OSStatus(eventNotHandledErr) }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                manager.eventHandler()
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            nil
        )
    }
}
