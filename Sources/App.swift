import SwiftUI
import ServiceManagement

@MainActor func copyText(_ value: String, to pasteboard: NSPasteboard = .general) {
    guard !value.clean.isEmpty else { return }
    pasteboard.clearContents()
    pasteboard.setString(value,forType:.string)
}

@MainActor final class Session: ObservableObject {
    let store: Store
    let board: Board
    let action: Action
    var target: WriteTarget?
    var original = ""
    @Published var source = ""
    @Published var destination = ""
    @Published var text = ""
    @Published var notice = ""
    @Published var sceneID: String
    @Published var override: [String]?
    @Published var pinned = false
    @Published var expanded = false
    @Published var recognizing = false
    @Published var permission = false
    init(_ action: Action, _ store: Store) {
        self.action = action
        self.store = store
        self.sceneID = store.value.active
        board = Board(store)
        board.onReady = { [weak self] card in self?.replace(card) }
    }
    var scene: SceneConfig? { store.value.scenes.first { $0.id == sceneID } }
    var ids: [String] { override ?? (scene?.follow == true ? [store.value.global] : scene?.ids ?? []) }
    var direction: Direction { Direction(text,source:source,target:destination,pair:store.value.languages) }
    func translate(initial: Bool = false) {
        notice = ""
        do {
            guard let scene else { throw Problem(L("scene.reselect")) }
            let (models,prompt) = try store.value.resolve(scene,override:override)
            let automatic = initial && action == .replace && target != nil && store.value.direct && store.value.replaced
            board.request(text:text,direction:direction,models:models,prompt:prompt,automatic:automatic,reuse:board.cards.map(\.id) != ids)
        } catch { board.error = error.localizedDescription }
    }
    func replace(_ card: Card) {
        guard card.complete, board.cards.contains(where:{ $0.attempt == card.attempt && $0.complete }),
              action == .replace, text.identical(original) else { return }
        let outcome = target?.write(card.output) ?? .blocked
        target = nil
        switch outcome {
        case .verified:
            notice = L("write.success")
            if !store.value.replaced { store.update { $0.replaced = true } }
        case .unchanged:
            notice = L("write.same")
        case .unverified:
            notice = L("write.check")
        case .blocked:
            notice = L("write.blocked")
        }
    }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    let store: Store
    let extractionPasteboard: NSPasteboard
    init(defaults: UserDefaults = .standard, extractionPasteboard: NSPasteboard = .general) {
        store = Store(defaults:defaults)
        self.extractionPasteboard = extractionPasteboard
        super.init()
    }
    let hotKeys = HotKeys()
    let cropper = Cropper()
    var item: NSStatusItem!
    var panel: FloatingPanel?
    var settings: NSWindow?
    var session: Session?
    var ocr: Task<Void,Never>?
    var outside: Any?, inside: Any?
    @Published var conflicts: [Action:String] = [:]
    @Published var tab = 0
    var smoke: Bool { CommandLine.arguments.contains("--smoke-test") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if !smoke {
            for action in Action.allCases {
                if let shortcut = store.value.shortcuts[action.rawValue] {
                    do { try hotKeys.bind(action,shortcut) }
                    catch { conflicts[action] = error.localizedDescription }
                }
            }
        }
        hotKeys.perform = { [weak self] action in self?.perform(action) }
        item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName:"bird.fill",accessibilityDescription:L("app.name"))
        item.button?.toolTip = L("app.name")
        store.changed = { [weak self] in self?.menu() }
        menu()
        if smoke {
            show(Session(.input,store),anchor:nil)
            DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
                guard self.item.menu != nil, self.panel?.isVisible == true else { exit(1) }
                self.dismiss()
                for tab in [0,3] {
                    self.preferences(tab)
                    guard self.settings?.isVisible == true,
                          self.settings?.contentView is NSHostingView<SettingsView> else { exit(1) }
                    self.settings?.close()
                }
                NSApp.terminate(nil)
            }
        } else if !store.value.tried {
            perform(.input)
            store.update { $0.tried = true }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { perform(.input) }
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { hotKeys.releaseAll(); dismiss(); cropper.cancel() }
    func menu() {
        settings?.title = L("settings.title")
        item.button?.toolTip = L("app.name")
        item.button?.image?.accessibilityDescription = L("app.name")
        let menu = NSMenu()
        let active = store.value.scenes.first { $0.id == store.value.active }?.name ?? L("choose")
        let scenes = NSMenu()
        for scene in store.value.scenes {
            let entry = scenes.addItem(withTitle:scene.name,action:#selector(selectScene(_:)),keyEquivalent:"")
            entry.representedObject = scene.id
            entry.target = self
            entry.state = store.value.active == scene.id ? .on : .off
        }
        menu.addItem(withTitle:L("menu.scene", active),action:nil,keyEquivalent:"").submenu = scenes
        menu.addItem(.separator())
        for action in Action.allCases {
            let shortcut = store.value.shortcuts[action.rawValue]
            let key = conflicts[action] != nil ? L("shortcut.conflict") : shortcut?.label ?? ""
            let entry = menu.addItem(withTitle:"\(action.title)      \(key)",action:#selector(runAction(_:)),keyEquivalent:"")
            entry.target = self
            entry.representedObject = action.rawValue
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:L("menu.settings"),action:#selector(openSettings),keyEquivalent:",").target = self
        menu.addItem(withTitle:L("menu.quit"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.menu = menu
    }
    @objc func selectScene(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        store.update { $0.active = id }
        if let scene = store.value.scenes.first(where: { $0.id == id }), (try? store.value.resolve(scene)) == nil { preferences(3) }
    }
    @objc func runAction(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let action = Action(rawValue:id) {
            DispatchQueue.main.async { self.perform(action) }
        }
    }
    @objc func openSettings() { preferences(0) }
    func preferences(_ index: Int) {
        session?.board.disarm()
        tab = index
        if settings == nil {
            let window = NSWindow(contentRect:NSRect(x:0,y:0,width:830,height:690),
                                  styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
            window.title = L("settings.title")
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.delegate = self
            window.center()
            settings = window
        }
        // A new NSWindow already has an empty NSView. Replace it on first open, too.
        if let window = settings, !(window.contentView is NSHostingView<SettingsView>) {
            window.contentView = NSHostingView(rootView:SettingsView(app:self,store:store))
        }
        if let panel { panel.level = .normal }
        NSApp.activate(ignoringOtherApps:true)
        settings?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === panel { dismiss() }
        else if let window = notification.object as? NSWindow, window === settings {
            window.contentView = nil
            panel?.level = .floating
        }
    }
    func dismiss() {
        ocr?.cancel()
        ocr = nil
        session?.board.clear()
        session = nil
        if let outside { NSEvent.removeMonitor(outside); self.outside = nil }
        if let inside { NSEvent.removeMonitor(inside); self.inside = nil }
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
    }
    func perform(_ action: Action) {
        dismiss()
        cropper.cancel()
        let state = Session(action,store)
        switch action {
        case .input:
            state.text = store.value.tried ? "" : sample
            show(state,anchor:nil)
        case .read,.replace:
            guard AXIsProcessTrusted() else {
                state.permission = true
                state.notice = L("access.notice")
                show(state,anchor:nil)
                return
            }
            do {
                let selected = try Selection.read(replace:action == .replace)
                state.text = selected.text
                state.original = selected.text
                state.target = selected.target
                show(state,anchor:selected.anchor ?? NSEvent.mouseLocation)
                state.translate(initial:true)
            } catch {
                state.notice = error.localizedDescription
                show(state,anchor:NSEvent.mouseLocation)
            }
        case .capture,.extract:
            guard CGPreflightScreenCaptureAccess() else {
                state.permission = true
                state.notice = L("screen.notice")
                show(state,anchor:nil)
                return
            }
            cropper.begin { [weak self] region in self?.recognize(state,region) }
        }
    }
    func recognize(_ state: Session, _ region: Region) {
        state.recognizing = true
        show(state,anchor:region.anchor)
        ocr = Task {
            do {
                let text = try await region.recognize(pair:store.value.languages)
                guard !Task.isCancelled, state === session else { return }
                state.recognizing = false
                if text.isEmpty { state.notice = L("ocr.empty"); return }
                if state.action == .extract {
                    copyText(text,to:extractionPasteboard)
                    state.notice = L("copied")
                    try await Task.sleep(for:.seconds(1))
                    if state === session { dismiss() }
                } else {
                    state.text = text
                    state.translate(initial:true)
                }
            } catch {
                if !Task.isCancelled {
                    state.recognizing = false
                    state.notice = L("ocr.failed")
                }
            }
        }
    }
    func show(_ state: Session, anchor: CGPoint?) {
        session = state
        let input = state.action == .input
        let small = state.action == .extract || state.permission || (!input && state.text.isEmpty && !state.recognizing)
        let screen = NSScreen.screens.first { $0.frame.contains(anchor ?? NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(x:0,y:0,width:1200,height:800)
        let width = min(area.width,small ? 470 : (state.ids.count > 1 ? 960 : 570))
        let height = min(area.height,small ? 200 : (input || state.action == .capture ? 500 : 405))
        var frame = NSRect(x:area.midX-width/2,y:area.midY-height/2,width:width,height:height)
        if let point = anchor {
            frame.origin.x = max(area.minX,min(point.x,area.maxX-width))
            let below = point.y-height-10
            frame.origin.y = below >= area.minY ? below : min(area.maxY-height,point.y+32)
        }
        let window = FloatingPanel(contentRect:frame,styleMask:[.nonactivatingPanel,.titled,.fullSizeContentView,.resizable],backing:.buffered,defer:false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.minSize = NSSize(width:400,height:small ? 170 : 310)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.level = .floating
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
        window.delegate = self
        window.contentView = NSHostingView(rootView:PanelView(app:self,state:state,board:state.board,store:store).ignoresSafeArea())
        panel = window
        window.setFrame(frame,display:true)
        if input { window.makeKeyAndOrderFront(nil) } else { window.orderFrontRegardless() }
        let events: NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        outside = NSEvent.addGlobalMonitorForEvents(matching:events) { [weak self] _ in self?.clickAway() }
        inside = NSEvent.addLocalMonitorForEvents(matching:events) { [weak self] event in
            if let self, event.window === self.settings, self.settings != nil { self.clickAway() }
            return event
        }
    }
    func clickAway() {
        guard let session else { return }
        // Only a pending write can lose its target. Preserve the outcome after confirmation.
        if session.action == .replace, session.target != nil {
            session.target = nil
            session.board.disarm()
            session.notice = L("write.focus")
        }
        guard !session.pinned else { return }
        if session.action == .read || session.action == .capture || session.action == .extract { dismiss() }
    }
}

#if !TESTING
@main struct Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = App()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
#endif
