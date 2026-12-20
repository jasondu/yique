import AppKit

extension Regression {
    @MainActor static func editorChecks() async throws {
        let suite = "test.yique.editor." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let app = App(defaults:defaults)
        let first = NSTextView(frame:NSRect(x:12,y:105,width:555,height:76))
        let second = NSTextView(frame:NSRect(x:12,y:20,width:555,height:76))
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:580,height:206),styleMask:.titled,backing:.buffered,defer:false)
        window.title = "译雀 · 编辑器测试"
        window.center()
        let prefix = "Hi 👋, ", suffix = " Thanks! https://example.com"
        let full = prefix + sample + suffix
        let range = (full as NSString).range(of:sample)
        for field in [first,second] {
            field.string = full
            field.isRichText = false
            field.font = .systemFont(ofSize:17)
            window.contentView!.addSubview(field)
        }
        window.makeKeyAndOrderFront(nil)
        defer { app.dismiss(); window.orderOut(nil) }
        NSApp.activate(ignoringOtherApps:true)
        func select(_ field: NSTextView) async throws {
            window.makeFirstResponder(field)
            field.setSelectedRange(range)
            try await Task.sleep(for:.milliseconds(220))
        }
        let secure = NSSecureTextField(frame:NSRect(x:10,y:0,width:300,height:20))
        window.contentView!.addSubview(secure)
        window.makeFirstResponder(secure)
        try await Task.sleep(for:.milliseconds(180))
        do {
            _ = try Selection.focused()
            check(false,"secure input not rejected")
        } catch {
            check(error.localizedDescription.contains("安全") || error.localizedDescription.contains("保护"),"secure field blocks access")
        }
        try await select(first)
        let original = try Selection.read(replace:true)
        check(original.text == sample && original.anchor != nil,"read exact AX selection and location")
        check(original.target != nil,"AppKit exposes monitored, writable selected text")
        try await select(second)
        check(original.target?.write("wrong field") == false && first.string == full && second.string == full,
              "same selection in another editor blocks replacement")
        let beforeSwitch = try Selection.read(replace:true)
        try await select(first)
        try await select(second)
        check(beforeSwitch.target?.write("wrong focus") == false,"focus change and return still invalidates target")
        let originalTitle = window.title
        let beforeConversation = try Selection.read(replace:true)
        window.title = "另一个测试会话"
        try await Task.sleep(for:.milliseconds(130))
        check(beforeConversation.target?.write("wrong conversation") == false,"conversation title change blocks write")
        window.title = originalTitle
        try await select(second)
        let beforeMove = try Selection.read(replace:true)
        second.setSelectedRange(NSRange(location:0,length:0))
        try await Task.sleep(for:.milliseconds(120))
        check(beforeMove.target?.write("wrong range") == false && second.string == full,"caret movement invalidates write")
        try await select(first)
        let selected = try Selection.read(replace:true)
        let state = Session(.replace,app.store)
        state.target = selected.target
        state.text = selected.text
        state.original = selected.text
        app.show(state,anchor:selected.anchor)
        state.translate(initial:true)
        for _ in 0..<100 {
            if state.board.cards.first?.phase != .loading { break }
            try await Task.sleep(for:.milliseconds(100))
        }
        guard let result = state.board.cards.first, result.complete else { throw Problem("Apple 没有返回完整译文") }
        check(first.string == full && state.target != nil,"first replacement always previews")
        state.replace(result)
        check(first.string == prefix + result.output + suffix && second.string == full,"exact AX replacement preserves prefix, signature and link")
        app.dismiss()
        first.string = full
        try await select(first)
        app.store.update { $0.direct = true }
        let fresh = try Selection.read(replace:true)
        let compare = Session(.replace,app.store)
        compare.text = fresh.text
        compare.original = fresh.text
        compare.target = fresh.target
        guard let port = CommandLine.arguments.last.flatMap(Int.init) else { throw Problem("请运行 python3 Tests/mock.py --editor") }
        let models = ["first","second"].map { Model(name:$0,base:"http://127.0.0.1:\(port)/v1",model:$0) }
        app.store.update { $0.models += models; $0.approved.insert(Job.consent(models)!) }
        compare.override = models.map(\.id)
        compare.translate(initial:true)
        let group = compare.board
        check(group.cards.count == 2 && !group.automatic,"comparison suppresses direct mode")
        try await waitFor { group.cards[0].complete && group.cards[1].output == "sec" }
        compare.replace(group.cards[1])
        check(first.string == full && compare.target != nil,"first completion and partial cannot write")
        try await waitFor { group.cards[1].complete }
        compare.replace(group.cards[1])
        check(first.string == prefix + "second" + suffix && second.string == full,"later chosen result replaces only selection")
        group.clear()
        first.string = full
        try await select(first)
        let direct = Session(.replace,app.store)
        direct.target = try Selection.read(replace:true).target
        direct.text = sample
        direct.original = sample
        app.show(direct,anchor:nil)
        direct.translate(initial:true)
        try await waitFor { direct.board.cards.first?.complete == true }
        check(first.string == prefix + direct.board.cards[0].output + suffix,"single Apple result can replace after explicit opt-in")
    }
}
