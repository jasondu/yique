import AppKit

// A separate, local editing surface for manual checks with the unmodified Yique.app.
@MainActor final class Fixture: NSObject, NSApplicationDelegate, NSTextViewDelegate {
    let window = NSWindow(contentRect:NSRect(x:0,y:0,width:700,height:378),
                          styleMask:[.closable,.titled,.miniaturizable],backing:.buffered,defer:false)
    let fields = [NSTextView(), NSTextView()]
    let sample = "这个问题已经修复，请再检查一下。"
    let prefix = "Hi 👋, ", suffix = " Thanks! https://example.com"
    let status = NSTextField(labelWithString:"")
    var secondConversation = false {
        didSet { window.title = "译雀 · 安全替换测试" + (secondConversation ? " · 会话 B" : "") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let controls: [(String,Selector)] = [("选中第1框",#selector(selectField)),
            ("选中第2框",#selector(selectField)), ("切换测试会话",#selector(toggleTitle)), ("重置例句",#selector(reset))]
        for (i,item) in controls.enumerated() {
            let button = NSButton(title:item.0,target:self,action:item.1)
            button.tag = i
            button.frame = NSRect(x:14+i*166,y:329,width:163,height:34)
            window.contentView!.addSubview(button)
        }
        for (i,field) in fields.enumerated() {
            field.frame = NSRect(x:20,y:236-i*93,width:660,height:80)
            field.isRichText = false
            field.font = .systemFont(ofSize:18)
            field.textContainerInset = NSSize(width:8,height:8)
            field.delegate = self
            window.contentView!.addSubview(field)
        }
        let password = NSSecureTextField(frame:NSRect(x:20,y:94,width:660,height:30))
        password.placeholderString = "空白密码框 · 仅测试保护提示，请勿输入密码"
        window.contentView!.addSubview(password)
        let hint = NSTextField(labelWithString:"本窗口没有发送功能。选中句子后按 ⌥R 预览替换，按 ⌥D 测试划词。")
        hint.frame = NSRect(x:22,y:55,width:655,height:22)
        window.contentView!.addSubview(hint)
        status.frame = NSRect(x:22,y:22,width:655,height:24)
        status.font = .systemFont(ofSize:14,weight:.medium)
        window.contentView!.addSubview(status)
        window.center()
        reset()
        present()
    }

    func present() {
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        present()
        return true
    }
    @objc func toggleTitle() { secondConversation.toggle() }
    @objc func reset() {
        secondConversation = false
        for field in fields { field.string = prefix + sample + suffix }
        report()
        select(0)
    }
    @objc func selectField(_ button: NSButton) {
        present()
        select(button.tag)
    }
    func select(_ index: Int) {
        let field = fields[index]
        window.makeFirstResponder(field)
        let range = (field.string as NSString).range(of:sample)
        if range.location != NSNotFound { field.setSelectedRange(range) }
        else { status.stringValue = "请先重置例句，再选择该框。" }
    }
    func textDidChange(_ notification: Notification) { report() }
    func report() {
        status.stringValue = fields.enumerated().map { index, field in
            let s = field.string
            let detail = s == prefix + sample + suffix ? "原文未变" :
                (s.hasPrefix(prefix) && s.hasSuffix(suffix) ? "正文已变化，首尾保留" : "首尾已变化")
            return "第\(index+1)框 · " + detail
        }.joined(separator:"      ")
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let fixture = Fixture()
    app.delegate = fixture
    withExtendedLifetime(fixture) { app.run() }
}
