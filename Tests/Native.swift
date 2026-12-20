import AppKit
import Translation

extension Regression {
    @MainActor static func native() async throws {
        _ = NSApplication.shared
        let image = NSImage(size:NSSize(width:1200,height:220))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x:0,y:0,width:1200,height:220).fill()
        let attributes: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:56),.foregroundColor:NSColor.black]
        (sample as NSString).draw(at:NSPoint(x:36,y:120),withAttributes:attributes)
        ("你好世界" as NSString).draw(at:NSPoint(x:36,y:26),withAttributes:attributes)
        image.unlockFocus()
        let result = try Region.ocr(image.cgImage(forProposedRect:nil,context:nil,hints:nil)!)
        check(result.contains("check") && result.contains("你好"),"Vision bilingual in-memory OCR")
        let account = UUID().uuidString
        let key = UUID().uuidString
        try Vault.add(key,account)
        defer { try? Vault.delete(account) }
        check(try Vault.read(account) == key,"temporary Keychain round trip")
        try Vault.delete(account)
        check((try? Vault.read(account)) == nil,"temporary Keychain entry removed")
        let suite = "native.yique." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let store = Store(defaults:defaults)
        var draft = Model(name:"example",base:"https://example.com",model:"mock")
        try store.save(draft,key:key)
        let reference = store.value.models.last!.credential!
        defer { try? Vault.delete(reference) }
        check(try Vault.read(reference) == key,"saved reference can retrieve key")
        check(!String(decoding:defaults.data(forKey:"settings")!,as:UTF8.self).contains(key),"no key in settings")
        draft.base = "https://example.org"
        try store.save(draft,key:"")
        check(store.value.models.last?.credential == nil && (try? Vault.read(reference)) == nil,"address change clears key")
        try store.save(draft,key:key)
        let second = store.value.models.last!.credential!
        defer { try? Vault.delete(second) }
        try store.save(draft,key:"",delete:true)
        check((try? Vault.read(second)) == nil,"deleting model cleans key")
        for (from,to) in [("en","zh-Hans"),("zh-Hans","en")] {
            let status = await LanguageAvailability().status(from:.init(identifier:from),to:.init(identifier:to))
            print("Apple language pack",from,to,status)
        }
    }
}

extension Regression {
    @MainActor static func panelTest() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let app = App()
        let state = Session(.input,app.store)
        state.text = sample
        state.sceneID = "daily"
        state.override = ["apple"]
        DispatchQueue.main.async {
            app.show(state,anchor:nil)
            Task { @MainActor in
                try await Task.sleep(for:.milliseconds(600))
                guard let editor = app.panel?.firstResponder as? SourceEditor else {
                    check(false,"editor focus")
                    return
                }
                check(editor.string == sample,"editor first launch")
                let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:0,
                    windowNumber:0,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",isARepeat:false,keyCode:36)!
                editor.keyDown(with:event)
                check(state.board.cards.count == 1,"Return starts one Apple task")
                for _ in 0..<80 {
                    if state.board.cards.first?.phase != .loading { break }
                    try await Task.sleep(for:.milliseconds(100))
                }
                let phase = state.board.cards.first?.phase
                print("System translation state",phase as Any)
                try await Task.sleep(for:.milliseconds(300))
                if let view = app.panel?.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                    view.cacheDisplay(in:view.bounds,to:bitmap)
                    try bitmap.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/input-test.png"))
                }
                check(phase == .download || phase == .ready,"language pack guidance or translation")
                app.dismiss()
                check(state.board.cards.isEmpty && app.panel == nil,"close releases results")
                let reading = Session(.read,app.store)
                reading.text = sample
                app.show(reading,anchor:NSEvent.mouseLocation)
                check(app.panel?.isKeyWindow == false,"reading starts without key focus")
                reading.pinned = true
                app.clickAway()
                check(app.panel != nil,"pin keeps reading visible")
                reading.pinned = false
                app.clickAway()
                check(app.panel == nil,"outside dismissal")
                application.terminate(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+16) { exit(1) }
        application.run()
    }
}
