import Carbon
import Foundation

@MainActor
public final class HotkeyManager {
    public static let shared = HotkeyManager()

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private var handlers: [UInt32: @MainActor () -> Void] = [:]

    private init() {}

    public func registerDefaultHotkeys(
        onRegion: @escaping @MainActor () -> Void,
        onWindow: @escaping @MainActor () -> Void,
        onFullscreen: @escaping @MainActor () -> Void,
        onShowEditor: @escaping @MainActor () -> Void
    ) {
        unregisterAll()
        installHandlerIfNeeded()

        // Cmd + Shift + 1 (Region), 2 (Window), 3 (Fullscreen), 0 (Editor)
        let modifiers = UInt32(cmdKey | shiftKey)
        register(id: 1, keyCode: UInt32(kVK_ANSI_1), modifiers: modifiers, handler: onRegion)
        register(id: 2, keyCode: UInt32(kVK_ANSI_2), modifiers: modifiers, handler: onWindow)
        register(id: 3, keyCode: UInt32(kVK_ANSI_3), modifiers: modifiers, handler: onFullscreen)
        register(id: 4, keyCode: UInt32(kVK_ANSI_0), modifiers: modifiers, handler: onShowEditor)
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            if let ref {
                UnregisterEventHotKey(ref)
            }
        }
        hotKeyRefs.removeAll()
        handlers.removeAll()
    }

    private func register(id: UInt32, keyCode: UInt32, modifiers: UInt32, handler: @escaping @MainActor () -> Void) {
        handlers[id] = handler
        let hotKeyID = EventHotKeyID(signature: OSType(0x43504954), id: id) // 'CPIT'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr {
            hotKeyRefs.append(ref)
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let callback: EventHandlerUPP = { _, event, _ -> OSStatus in
            var hotKeyID = EventHotKeyID()
            let err = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard err == noErr else { return err }
            let id = hotKeyID.id
            Task { @MainActor in
                HotkeyManager.shared.handlers[id]?()
            }
            return noErr
        }

        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &eventHandlerRef)
    }
}
