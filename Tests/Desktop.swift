import AppKit
import ScreenCaptureKit
import Translation
import SwiftUI

extension Regression {
    @MainActor static func testKeys() throws {
        _ = NSApplication.shared
        let keys = HotKeys()
        let suite = "test.yique.keys." + CommandLine.arguments[2]
        let defaults = UserDefaults(suiteName:suite)!
        let store = Store(defaults:defaults)
        let chord = Shortcut(letter:"Y",command:true,control:true,shift:true)
        let taken = Shortcut(letter:"U",command:true,control:true,shift:true)
        if CommandLine.arguments.last == "save" {
            try keys.bind(.read,chord)
            store.update { $0.shortcuts[Action.read.rawValue] = chord }
            check(defaults.synchronize(),"persist changed shortcut")
            return // the following process must acquire this same binding
        }
        defer { defaults.removePersistentDomain(forName:suite) }
        let previous = store.value.shortcuts[Action.read.rawValue]!
        check(previous == chord,"shortcut survived a process restart")
        try keys.bind(.read,previous)
        try keys.bind(.input,taken)
        let collision: Void? = try? keys.bind(.read,taken)
        check(collision == nil,"Carbon rejects occupied combination")
        check((try? keys.bind(.extract,chord)) == nil,"failed update retains original hotkey")
        var disabled = chord
        disabled.enabled = false
        try keys.bind(.read,disabled)
        try keys.bind(.extract,chord)
        keys.releaseAll()
        let another = HotKeys()
        try another.bind(.capture,taken)
        try another.bind(.replace,chord)
        check(true,"disable and release free both original bindings")
    }

    @MainActor static func desktop() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        DispatchQueue.main.async {
            Task { @MainActor in
                do {
                    if CommandLine.arguments.contains("--fixture-capture") { try await fixtureCapture() }
                    else if CommandLine.arguments.contains("--editor") { try await editorChecks() }
                    else { try await desktopChecks() }
                    print("Passed \(passed) desktop checks")
                    application.terminate(nil)
                } catch {
                    print("FAIL",error.localizedDescription)
                    exit(1)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+80) { exit(1) }
        application.run()
    }

    // Capture only the separate replacement fixture. Never fall back to the whole display.
    @MainActor static func fixtureCapture() async throws {
        guard CGPreflightScreenCaptureAccess() else { throw Problem("测试进程没有录屏权限") }
        let expected = URL(fileURLWithPath:".build/ReplacementFixture.app").resolvingSymlinksInPath()
        let bundle = "com.github.jasondu.yique.replacement-fixture"
        guard let fixture = NSRunningApplication.runningApplications(withBundleIdentifier:bundle)
            .first(where: { $0.bundleURL?.resolvingSymlinksInPath().path == expected.path }) else {
            throw Problem("请先启动本项目的 ReplacementFixture.app")
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
        guard let window = content.windows.first(where: {
            $0.owningApplication?.processID == fixture.processIdentifier && $0.title == "译雀 · 安全替换测试"
        }), let display = content.displays.first(where: { $0.frame.contains(window.frame) }),
            let screen = NSScreen.screens.first(where: {
                $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 == display.displayID
            }) else { throw Problem("请重置例句并将测试窗口完整移到一块显示器内") }
        // The second editor is 143 points above the bottom of the fixed-size content view.
        let rect = CGRect(x:window.frame.minX - display.frame.minX + 20,
                          y:window.frame.maxY - display.frame.minY - 143 - 80,width:660,height:80)
        let region = Region(display:display.displayID,rect:rect,scale:screen.backingScaleFactor,
                            anchor:CGPoint(x:screen.frame.minX + rect.minX,y:screen.frame.maxY - rect.maxY),
                            isolatedWindow:window.windowID)
        let suite = "test.yique.capture." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        let scratch = NSPasteboard.withUniqueName()
        let app = App(defaults:defaults,extractionPasteboard:scratch)
        defer { app.dismiss(); scratch.releaseGlobally(); defaults.removePersistentDomain(forName:suite) }
        let extraction = Session(.extract,app.store)
        app.recognize(extraction,region)
        await app.ocr?.value
        let text = scratch.string(forType:.string) ?? ""
        check(text.contains("修复") && text.contains("检查") && text.contains("example.com") &&
              extraction.board.cards.isEmpty,"separate editor mixed-language OCR to private pasteboard")
        app.dismiss()
        let before = scratch.changeCount
        let capture = Session(.capture,app.store)
        capture.override = ["apple"]
        app.recognize(capture,region)
        await app.ocr?.value
        check(capture.text == text && capture.direction.source == "zh-Hans" && capture.direction.target == "en",
              "screenshot translation recognizes the same source and language")
        try await waitFor { capture.board.cards.first?.complete == true }
        let output = capture.board.cards[0].output.lowercased()
        check((output.contains("fix") || output.contains("resolv")) && scratch.changeCount == before,
              "Apple translates external window without copying the result")
        func sourceEditor(_ view: NSView) -> SourceEditor? {
            if let editor = view as? SourceEditor { return editor }
            for child in view.subviews {
                if let editor = sourceEditor(child) { return editor }
            }
            return nil
        }
        guard let root = app.panel?.contentView, let editor = sourceEditor(root) else {
            throw Problem("截图原文编辑器未显示")
        }
        let corrected = "这个问题已经修复，请再检查一下。"
        editor.string = corrected
        editor.didChangeText()
        check(capture.text == corrected && capture.board.cards.isEmpty,
              "editing OCR text removes the previous translation")
        let enter = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
            windowNumber:0,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!
        editor.keyDown(with:enter)
        try await waitFor { capture.board.cards.first?.complete == true }
        check(capture.board.cards[0].job.text == corrected && scratch.changeCount == before,
              "Return retranslates the corrected text without recapturing or copying")
    }

    @MainActor static func desktopChecks() async throws {
        let suite = "test.yique.ui." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        let scratch = NSPasteboard.withUniqueName()
        defer { defaults.removePersistentDomain(forName:suite); scratch.releaseGlobally() }
        let app = App(defaults:defaults,extractionPasteboard:scratch)
        defer { app.dismiss(); app.cropper.cancel() }
        app.item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(app.item) }
        app.store.changed = { [weak app] in app?.menu() }
        app.preferences(0)
        for language in ["en","ja","ko","zh-Hant","zh-Hans"] {
            app.store.setInterface(language)
            try await Task.sleep(for:.milliseconds(250))
            let menu = app.item.menu?.items ?? []
            check(app.settings?.title == L("settings.title") && menu.contains { $0.title.hasPrefix(Action.read.title) } &&
                  app.store.value.scenes[0].name == L("scene.daily"), "live settings and menu in " + language)
        }
        app.settings?.close()
        for index in [0,2,3,4,1] {
            app.preferences(index)
            try await Task.sleep(for:.milliseconds(220))
            check(app.settings?.contentView is NSHostingView<SettingsView> && app.settings?.isVisible == true &&
                  app.tab == index,"settings host visible on tab \(index)")
            app.settings?.close()
        }
        let screen = NSScreen.main!
        if !AXIsProcessTrusted() {
            for action in [Action.read,.replace] {
                app.perform(action)
                check(app.session?.permission == true && app.session?.board.cards.isEmpty == true,"AX denied: no request for \(action)")
            }
            app.dismiss()
        }
        let installed = await LanguageAvailability().status(from:.init(identifier:"en"),to:.init(identifier:"zh-Hans"))
        if installed == .installed {
            for (input,expected) in [(sample,"[一-鿿]"),("这个问题已经修复，请再检查一下。","[a-zA-Z]")] {
                let state = Session(.input,app.store)
                state.text = input
                app.show(state,anchor:nil)
                state.translate()
                for _ in 0..<200 {
                    if state.board.cards.first?.phase != .loading { break }
                    try await Task.sleep(for:.milliseconds(100))
                }
                let card = state.board.cards.first
                check(card?.complete == true && card?.output.range(of:expected,options:.regularExpression) != nil,
                      "AppKit Apple translation \(state.direction.source) → \(state.direction.target)")
                print("Fixed sample translation:",card?.output ?? "")
                app.dismiss()
            }
        } else { print("SKIP missing language packs") }
        let visible = screen.visibleFrame
        for x in [visible.minX+1,visible.maxX-1] {
            for y in [visible.minY+1,visible.maxY-1] {
                let state = Session(.read,app.store)
                state.text = sample
                app.show(state,anchor:CGPoint(x:x,y:y))
                check(visible.contains(app.panel!.frame) && !app.panel!.isKeyWindow,"edge containment without focus")
                app.dismiss()
            }
        }
        guard CGPreflightScreenCaptureAccess() else { print("SKIP missing screen capture permission"); return }
        let frame = NSRect(x:visible.minX+16,y:visible.maxY-202,width:620,height:184)
        let fixture = NSWindow(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        fixture.backgroundColor = .white
        fixture.hasShadow = false
        let label = NSTextField(labelWithString:sample)
        label.font = .systemFont(ofSize:38)
        label.textColor = .black
        label.frame = NSRect(x:10,y:95,width:590,height:64)
        fixture.contentView!.addSubview(label)
        fixture.orderFrontRegardless()
        defer { fixture.orderOut(nil) }
        try await Task.sleep(for:.milliseconds(350))
        scratch.setString("unchanged",forType:.string)
        let before = scratch.changeCount
        app.cropper.begin { _ in check(false,"Esc invoked OCR") }
        let overlay = app.cropper.panels.first!
        let esc = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,windowNumber:overlay.windowNumber,
                                   context:nil,characters:"\u{1b}",charactersIgnoringModifiers:"\u{1b}",isARepeat:false,keyCode:53)!
        overlay.sendEvent(esc)
        check(app.cropper.panels.isEmpty && scratch.changeCount == before,"Esc closes all overlays and preserves pasteboard")

        func select(_ rectangle: CGRect) throws -> Region {
            var region: Region?
            app.cropper.begin { region = $0 }
            guard let panel = app.cropper.panels.first(where:{ $0.screen == screen }),let view = panel.contentView as? CropView else {
                throw Problem("Missing capture panel")
            }
            let rect = panel.convertFromScreen(rectangle)
            func event(_ type: NSEvent.EventType,_ x: CGFloat,_ y: CGFloat) -> NSEvent {
                NSEvent.mouseEvent(with:type,location:NSPoint(x:x,y:y),modifierFlags:[],timestamp:0,
                                   windowNumber:panel.windowNumber,context:nil,eventNumber:0,clickCount:1,pressure:1)!
            }
            view.mouseDown(with:event(.leftMouseDown,rect.maxX,rect.minY))
            view.mouseUp(with:event(.leftMouseUp,rect.minX,rect.maxY))
            guard var result = region else { throw Problem("No crop returned") }
            // Restrict ScreenCaptureKit to the synthetic window even if another app overlaps it.
            result.isolatedWindow = CGWindowID(fixture.windowNumber)
            return result
        }
        let blank = try select(fixture.convertToScreen(NSRect(x:14,y:20,width:380,height:45)))
        let empty = Session(.extract,app.store)
        app.recognize(empty,blank)
        await app.ocr?.value
        check(empty.notice.contains("没有识别") && scratch.changeCount == before,"blank area preserves pasteboard")
        app.dismiss()
        let region = try select(fixture.convertToScreen(label.frame))
        check(region.scale == screen.backingScaleFactor && region.rect.width == label.frame.width,"Retina crop in points")
        let extraction = Session(.extract,app.store)
        app.recognize(extraction,region)
        await app.ocr?.value
        check(scratch.string(forType:.string)?.contains("check this again") == true &&
              extraction.board.cards.isEmpty && extraction.board.pending.isEmpty,"silent OCR writes only recognized text")
        app.dismiss()
        if let port = CommandLine.arguments.last.flatMap(Int.init) {
            let base = "http://127.0.0.1:\(port)/v1"
            let first = Model(name:"Slow",base:base,model:"slow",stream:false)
            let second = Model(name:"Fast",base:base,model:"sse")
            app.store.update { $0.models += [first,second] }
            let state = Session(.capture,app.store)
            // The timeout is longer than a typical interaction. Outside clicks
            // must not dismiss this fixture before the retry assertion.
            state.pinned = true
            state.override = [first.id,second.id]
            app.recognize(state,region)
            await app.ocr?.value
            guard state.text.identical(sample) else { throw Problem("OCR fixture text mismatch") }
            check(state.board.pending.count == 2,"OCR comparison waits for consent")
            state.board.decline()
            check(state.board.cards.isEmpty,"no results after declining")
            state.translate()
            state.board.approve()
            try await waitFor { state.board.cards.last?.complete == true }
            check(state.board.cards.first?.phase == .loading,"second card finishes first")
            let token = state.board.cards[1].attempt
            // Wait for the real URLSession timeout, without shortening the production configuration.
            for _ in 0..<550 {
                if state.board.cards.first?.phase.busy != true { break }
                try await Task.sleep(for:.milliseconds(100))
            }
            check(state.board.cards.first?.phase == .failed(L("request.timeout")) &&
                  state.board.cards[1].complete && state.board.cards[1].attempt == token,
                  "first OCR model times out without disturbing the completed second card")
            state.board.retry(state.board.cards[0])
            try await waitFor { state.board.cards.first?.complete == true }
            check(state.board.cards[1].attempt == token && state.board.cards.map(\.output) == ["slow","你好"],
                  "retry retains completed card and OCR text")
            app.dismiss()
        }
    }
}
