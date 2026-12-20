import AppKit

// Some editors advertise AXSelectedText as writable but discard the setter.
private final class IgnoringEditor: NSTextView {
    private(set) var writes = 0
    override func setAccessibilitySelectedText(_ accessibilitySelectedText: String?) {
        writes += 1
    }
}

extension Regression {
    @MainActor static func editorChecks() async throws {
        let suite = "test.yique.editor." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let app = App(defaults:defaults)
        let first = NSTextView(frame:NSRect(x:12,y:105,width:555,height:76))
        let second = IgnoringEditor(frame:NSRect(x:12,y:20,width:555,height:76))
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
        check(original.target?.write("wrong field") == .blocked && first.string == full && second.string == full,
              "same selection in another editor blocks replacement")
        let beforeSwitch = try Selection.read(replace:true)
        try await select(first)
        try await select(second)
        check(beforeSwitch.target?.write("wrong focus") == .blocked,"focus change and return still invalidates target")
        let originalTitle = window.title
        let beforeConversation = try Selection.read(replace:true)
        window.title = "另一个测试会话"
        try await Task.sleep(for:.milliseconds(130))
        check(beforeConversation.target?.write("wrong conversation") == .blocked,"conversation title change blocks write")
        window.title = originalTitle
        try await select(second)
        let beforeMove = try Selection.read(replace:true)
        second.setSelectedRange(NSRange(location:0,length:0))
        try await Task.sleep(for:.milliseconds(120))
        check(beforeMove.target?.write("wrong range") == .blocked && second.string == full,"caret movement invalidates write")
        try await select(second)
        let same = try Selection.read(replace:true)
        check(same.target?.write(sample) == .unchanged && second.writes == 0, "identical output skips AX write")
        let ignored = try Selection.read(replace:true)
        let preview = Session(.replace,app.store)
        preview.target = ignored.target
        preview.text = ignored.text
        preview.original = ignored.text
        preview.translate(initial:true)
        preview.board.receive(preview.board.cards[0].attempt,.ready,"ignored")
        preview.replace(preview.board.cards[0])
        check(second.writes == 1 && second.string == full, "editor received and silently discarded one write")
        check(!app.store.value.replaced && preview.target == nil && preview.notice.contains("无法确认") &&
              preview.board.cards[0].output == "ignored", "unverified write preserves result and cannot unlock direct mode")
        check(ignored.target?.write("retry") == .blocked && second.writes == 1, "never retry an uncertain write")
        try await select(first)
        let extra = (full as NSString).range(of:"Thanks!")
        let beforeMultiple = try Selection.read(replace:true)
        first.selectedRanges = [NSValue(range:range),NSValue(range:extra)]
        try await Task.sleep(for:.milliseconds(150))
        check(first.selectedRanges.count == 2, "editor has two disjoint selections")
        check(beforeMultiple.target?.write("wrong ranges") == .blocked && first.string == full,
              "adding a second selection during preview blocks the original write")
        let multiple = try? Selection.read(replace:true)
        check(multiple?.target == nil, "multiple selection ranges do not offer replacement")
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
        check(app.store.value.replaced && state.notice == "已替换所选文字", "verified write enables opt-in")
        app.clickAway()
        check(state.notice == "已替换所选文字", "clicking outside after a completed write preserves the outcome")
        check(first.string == prefix + result.output + suffix && second.string == full,"exact AX replacement preserves prefix, signature and link")
        app.dismiss()
        first.string = full
        try await select(first)
        let pending = Session(.replace,app.store)
        pending.target = try Selection.read(replace:true).target
        pending.text = sample
        pending.original = sample
        app.show(pending,anchor:nil)
        pending.translate(initial:true)
        app.clickAway()
        check(pending.target == nil && pending.notice.contains("已切换焦点") && first.string == full,
              "outside click still revokes an unconfirmed write")
        app.dismiss()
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
        let interrupted = Session(.replace,app.store)
        interrupted.target = try Selection.read(replace:true).target
        interrupted.text = sample
        interrupted.original = sample
        interrupted.override = models.map(\.id)
        interrupted.translate(initial:true)
        try await waitFor { interrupted.board.cards.first?.complete == true }
        try await select(second)
        try await waitFor { interrupted.board.cards[1].complete }
        interrupted.replace(interrupted.board.cards[1])
        check(interrupted.notice.contains("焦点") && first.string == full && second.string == full && second.writes == 1,
              "switching identical editors during comparison blocks the later manual choice")
        interrupted.board.clear()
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
        app.dismiss()

        let readers = ["temporary","default","fixed"].map { Model(name:$0,base:models[0].base,model:$0,stream:false) }
        let fixed = SceneConfig(name:"固定模型",ids:[readers[2].id])
        app.store.update {
            $0.models += readers
            $0.scenes.append(fixed)
            $0.global = readers[1].id
            for model in readers { $0.approved.insert(Job.consent([model])!) }
        }
        first.string = full
        for (index,field) in [first,second,first].enumerated() {
            try await select(field)
            let read = Session(.read,app.store)
            read.text = try Selection.read(replace:false).text
            if index == 0 { read.override = [readers[0].id] }
            if index == 2 { read.sceneID = fixed.id }
            app.show(read,anchor:nil)
            read.translate(initial:true)
            try await waitFor { read.board.cards.first?.complete == true }
            check(read.board.cards.first?.output == readers[index].model && !app.panel!.isKeyWindow,
                  "new AX reading panel uses \(readers[index].model) model without stealing focus")
            app.dismiss()
        }
    }
}
