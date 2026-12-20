import AppKit
import Carbon

private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element,key as CFString,&value) == .success else { return nil }
    return value
}
private func element(_ app: AXUIElement, _ key: String) -> AXUIElement? {
    guard let ref = attribute(app,key), CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
    return (ref as! AXUIElement)
}

private func protectedInput(_ node: AXUIElement) -> Bool {
    attribute(node,kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole ||
        attribute(node,"AXProtectedContent") as? Bool == true
}

struct Snapshot: Equatable {
    let pid: pid_t
    let title: String
    let range: NSRange
    let selection: String
    let value: String
    func matches(_ other: Snapshot) -> Bool {
        self == other && value.identical(other.value) && selection.identical(other.selection) && title.identical(other.title)
    }
}

struct Selection {
    let text: String
    let anchor: NSPoint?
    let target: WriteTarget?

    static func focused() throws -> (pid_t,AXUIElement,AXUIElement) {
        guard !IsSecureEventInputEnabled() else { throw Problem(L("secure")) }
        #if TESTING
        // AX permits reading the process's own test controls. Never inspect another app in tests.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() else {
            throw Problem(L("test.focus"))
        }
        let app = NSRunningApplication.current
        #else
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else {
            throw Problem(L("access.allow"))
        }
        #endif
        let ref = AXUIElementCreateApplication(app.processIdentifier)
        guard let field = element(ref,kAXFocusedUIElementAttribute) else { throw Problem(L("access.failed")) }
        var node: AXUIElement? = field
        for _ in 0..<6 {
            guard let current = node else { break }
            if protectedInput(current) {
                throw Problem(L("secure.field"))
            }
            node = element(current,kAXParentAttribute)
        }
        return (app.processIdentifier,ref,field)
    }

    static func range(_ field: AXUIElement) -> (CFTypeRef,NSRange)? {
        var range = CFRange()
        guard let raw = attribute(field,kAXSelectedTextRangeAttribute), CFGetTypeID(raw) == AXValueGetTypeID(),
              AXValueGetValue(raw as! AXValue,.cfRange,&range), range.location >= 0, range.length > 0 else { return nil }
        return (raw,NSRange(location:range.location,length:range.length))
    }
    // Safari may expose a paragraph as the focused group, with the actual selection
    // represented by an opaque WebKit text marker range on its containing web area.
    static func webArea<Node>(from field: Node, role: (Node) -> String?, parent: (Node) -> Node?) -> Node? {
        var node: Node? = field
        for _ in 0..<16 {
            guard let current = node, let kind = role(current) else { return nil }
            switch kind {
            case "AXWebArea": return current
            case "AXGroup", "AXStaticText", "AXLink", "AXHeading", "AXList", "AXListItem",
                 "AXTable", "AXRow", "AXCell", "AXBlockQuote", "AXParagraph":
                node = parent(current)
            default: return nil
            }
        }
        return nil
    }

    private static func safariSelection(_ field: AXUIElement, pid: pid_t) -> String? {
        guard NSRunningApplication(processIdentifier:pid)?.bundleIdentifier == "com.apple.Safari",
              let area = webArea(from:field,role:{ node in
                  protectedInput(node) ? nil : attribute(node,kAXRoleAttribute) as? String
              },parent:{ element($0,kAXParentAttribute) }),
              let markers = attribute(area,"AXSelectedTextMarkerRange") else { return nil }
        var result: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(area,"AXStringForTextMarkerRange" as CFString,
                                                         markers,&result) == .success,
              let text = result as? String, !text.clean.isEmpty,
              let (currentPID,_,current) = try? focused(), currentPID == pid, CFEqual(current,field)
        else { return nil }
        return text
    }

    static func read(replace: Bool) throws -> Self {
        let (pid,app,field) = try focused()
        let selected = attribute(field,kAXSelectedTextAttribute) as? String
        if !replace, selected?.isEmpty != false, let text = safariSelection(field,pid:pid) {
            return Selection(text:text,anchor:nil,target:nil)
        }
        guard let text = selected else {
            throw Problem(L("access.unsupported"))
        }
        guard !text.clean.isEmpty else { throw Problem(L("select.text")) }
        var anchor: NSPoint?
        if let (raw,_) = range(field) {
            var bounds: CFTypeRef?, rect = CGRect.zero
            if AXUIElementCopyParameterizedAttributeValue(field,kAXBoundsForRangeParameterizedAttribute as CFString,raw,&bounds) == .success,
               let bounds, CFGetTypeID(bounds) == AXValueGetTypeID(), AXValueGetValue(bounds as! AXValue,.cgRect,&rect),
               let top = NSScreen.screens.first?.frame.maxY, rect.height > 0 {
                anchor = NSPoint(x:rect.minX,y:top - rect.maxY)
            }
        }
        return Selection(text:text,anchor:anchor,target:replace ? WriteTarget(pid,app,field,text) : nil)
    }
}

// Only monitor editors that expose both a precise write operation and change notifications.
final class WriteTarget {
    private let window: AXUIElement
    private let field: AXUIElement
    private let state: Snapshot
    private var observer: AXObserver?
    private var activeToken: NSObjectProtocol?
    private var invalid = false
    private static func singleSelection(_ field: AXUIElement, _ range: NSRange) -> Bool {
        // AXSelectedTextRange can describe only the first of several disjoint selections.
        var raw: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(field,kAXSelectedTextRangesAttribute as CFString,&raw)
        if status == .attributeUnsupported { return true } // Single-range editors use AXSelectedTextRange.
        var only = CFRange()
        guard status == .success, let ranges = raw as? [AnyObject], ranges.count == 1,
              CFGetTypeID(ranges[0]) == AXValueGetTypeID(),
              AXValueGetValue(ranges[0] as! AXValue,.cfRange,&only) else { return false }
        return only.location == range.location && only.length == range.length
    }
    private static func snapshot(_ pid: pid_t, _ window: AXUIElement, _ field: AXUIElement) -> Snapshot? {
        var editable = DarwinBoolean(false)
        guard let role = attribute(field,kAXRoleAttribute) as? String, [kAXTextFieldRole,kAXTextAreaRole].contains(role),
              AXUIElementIsAttributeSettable(field,kAXSelectedTextAttribute as CFString,&editable) == .success, editable.boolValue,
              let (_,range) = Selection.range(field), singleSelection(field,range),
              let value = attribute(field,kAXValueAttribute) as? String,
              let selection = attribute(field,kAXSelectedTextAttribute) as? String,
              let title = attribute(window,kAXTitleAttribute) as? String,
              range.location <= value.utf16.count, range.length <= value.utf16.count - range.location,
              (value as NSString).substring(with:range).identical(selection) else { return nil }
        return Snapshot(pid:pid,title:title,range:range,selection:selection,value:value)
    }
    init?(_ pid: pid_t, _ app: AXUIElement, _ field: AXUIElement, _ text: String) {
        guard let window = element(app,kAXFocusedWindowAttribute),
              let snapshot = Self.snapshot(pid,window,field), snapshot.selection.identical(text) else { return nil }
        self.window = window
        self.field = field
        state = snapshot
        var observer: AXObserver?
        guard AXObserverCreate(pid,{ _,_,_,pointer in
            if let pointer { Unmanaged<WriteTarget>.fromOpaque(pointer).takeUnretainedValue().invalid = true }
        }, &observer) == .success, let observer else { return nil }
        self.observer = observer
        for (item,key) in [(app,kAXFocusedWindowChangedNotification),(app,kAXFocusedUIElementChangedNotification),
                           (window,kAXTitleChangedNotification),(field,kAXSelectedTextChangedNotification),(field,kAXValueChangedNotification)] {
            guard AXObserverAddNotification(observer,item,key as CFString,Unmanaged.passUnretained(self).toOpaque()) == .success else { return nil }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes)
        activeToken = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didActivateApplicationNotification,
            object:nil,queue:.main) { [weak self] _ in self?.invalid = true }
    }
    deinit {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(),AXObserverGetRunLoopSource(observer),.commonModes) }
        if let activeToken { NSWorkspace.shared.notificationCenter.removeObserver(activeToken) }
    }
    enum Outcome { case blocked, unchanged, unverified, verified }

    func write(_ result: String) -> Outcome {
        guard !invalid, !result.clean.isEmpty, let (pid,app,current) = try? Selection.focused(), pid == state.pid,
              CFEqual(field,current), let focused = element(app,kAXFocusedWindowAttribute), CFEqual(window,focused),
              let now = Self.snapshot(pid,focused,current), state.matches(now), !invalid,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return .blocked }
        invalid = true
        guard !result.identical(state.selection) else { return .unchanged }
        // AX success only acknowledges the setter. Never retry or undo an uncertain write.
        guard AXUIElementSetAttributeValue(field,kAXSelectedTextAttribute as CFString,result as CFString) == .success,
              let (afterPID,afterApp,afterField) = try? Selection.focused(), afterPID == pid,
              CFEqual(field,afterField), let afterWindow = element(afterApp,kAXFocusedWindowAttribute),
              CFEqual(window,afterWindow), let title = attribute(afterWindow,kAXTitleAttribute) as? String,
              title.identical(state.title), let value = attribute(afterField,kAXValueAttribute) as? String
        else { return .unverified }
        let expected = (state.value as NSString).replacingCharacters(in:state.range,with:result)
        return value.identical(expected) ? .verified : .unverified
    }
}

final class HotKeys {
    private var refs: [Action:EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    var perform: ((Action) -> Void)?
    static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init)
    private static let codes: [UInt32] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6]
    init() {
        var event = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,event,context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                    nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr, key.signature == 0x59515145,
                  Int(key.id) < Action.allCases.count else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            manager.perform?(Action.allCases[Int(key.id)])
            return noErr
        },1,&event,Unmanaged.passUnretained(self).toOpaque(),&handler)
    }
    func bind(_ action: Action, _ shortcut: Shortcut) throws {
        var next: EventHotKeyRef?
        if shortcut.enabled {
            guard shortcut.option || shortcut.command || shortcut.control, let index = Self.letters.firstIndex(of:shortcut.letter)
            else { throw Problem(L("shortcut.modifier")) }
            var modifiers = 0
            if shortcut.command { modifiers |= cmdKey }
            if shortcut.option { modifiers |= optionKey }
            if shortcut.control { modifiers |= controlKey }
            if shortcut.shift { modifiers |= shiftKey }
            let id = EventHotKeyID(signature:0x59515145,id:UInt32(Action.allCases.firstIndex(of:action)!))
            guard handler != nil, RegisterEventHotKey(Self.codes[index],UInt32(modifiers),id,GetApplicationEventTarget(),0,&next) == noErr
            else { throw Problem(L("shortcut.taken", shortcut.label)) }
        }
        if let old = refs[action] { UnregisterEventHotKey(old) }
        refs[action] = next
    }
    func releaseAll() {
        for ref in refs.values { UnregisterEventHotKey(ref) }
        refs.removeAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
    }
    deinit { releaseAll() }
}
