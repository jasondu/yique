import Foundation
import AppKit

@main struct Regression {
    @MainActor static var passed = 0
    @MainActor static func check(_ ok: Bool, _ name: String) {
        guard ok else { print("FAIL",name); exit(1) }
        passed += 1
        print("PASS",name)
    }
    @MainActor static func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<500 {
            if condition() { return }
            try await Task.sleep(for:.milliseconds(10))
        }
        throw Problem("Timed out waiting for card")
    }
    @MainActor static func main() async throws {
        if CommandLine.arguments.contains(where: { ["--desktop","--editor","--fixture-capture"].contains($0) }) {
            desktop()
            return
        }
        if CommandLine.arguments.contains("--hotkeys") {
            try testKeys()
            return
        }
        if CommandLine.arguments.contains("--panel") {
            panelTest()
            return
        }
        if CommandLine.arguments.contains("--native") {
            try await native()
            return
        }
        try localizationChecks()
        let suite = "test.yique." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let store = Store(defaults:defaults)
        let direction = Direction(sample)
        check(direction.source == "en" && direction.target == "zh-Hans","English direction")
        check(Direction("这个问题已经修复").target == "en","Chinese direction")
        check(Direction("hello",source:"en",target:"ja").target == "ja","manual target")
        let prompt = Prompt.defaults[0]
        let code = "var obj = { {{source_lang}} }"
        let expanded = try prompt.expand(code,direction)
        check(expanded.hasSuffix(code) && expanded.contains("英语") && expanded.contains("简体中文"),"one-pass substitution")
        for body in ["test", "{{text}} {{unknown}}","{{text","}} {{text}}"] {
            let invalid = Prompt(name:"x",body:body)
            check((try? invalid.expand("x",direction)) == nil,"bad template rejected")
        }
        let base = "http://127.0.0.1:\(CommandLine.arguments[1])/v1/"
        func model(_ name: String) -> Model { Model(name:name,base:base,model:name) }
        var a = model("sse")
        var b = model("slow")
        b.stream = false
        check(a.endpoint?.absoluteString == base+"chat/completions","endpoint")
        for bad in ["http://example.com","http://127.0.0.1.evil","https://user:pass@foo","file:///tmp","https://foo?key=test","http://localhost@evil.com","http://127.0.0.256"] {
            check(Model(base:bad).endpoint == nil,"reject insecure address")
        }
        check(Model(base:"http://[::1]:1234").endpoint != nil,"IPv6 loopback")
        try store.save(a,key:"")
        try store.save(b,key:"")
        var config = Store(defaults:defaults).value
        check(config.models == [.apple,a,b],"same-host models survive restart")
        a.credential = "reference"
        var changed = a
        changed.base = "https://example.com"
        check(changed.updated(from:a,newKey:"",removeKey:false).credential == nil,"key isolation")
        check(Job.consent([a,b]) != Job.consent([changed,b]),"new endpoint invalidates consent")
        check(Job.consent([a,b]) == Job.consent([b,a]),"order-independent recipients")
        a.credential = nil
        config.global = a.id
        let fixed = SceneConfig(name:"fixed",ids:[b.id])
        check(try config.resolve(config.scenes[0]).0 == [a],"follow default")
        check(try config.resolve(fixed).0 == [b],"fixed unaffected")
        check(try config.resolve(fixed,override:[a.id]).0 == [a],"temporary override")
        check((try? config.resolve(fixed,override:["apple"],prompt:Prompt.defaults[1])) == nil,"Apple capability guard")
        config.models[2].enabled = false
        check((try? config.resolve(fixed)) == nil,"disabled target fails closed")
        config.models.removeLast()
        check((try? config.resolve(fixed)) == nil,"deleted target fails closed")
        let copied = try store.saveScene(store.value.scenes[0],template:prompt,copy:true)
        let restarted = Store(defaults:defaults)
        check(try restarted.value.resolve(copied.0).1 == copied.1 && copied.1.id != prompt.id,
              "copied plain template still works on Apple after restart")
        let custom = Prompt(name:"custom",body:"Technical: {{text}}")
        check((try? restarted.saveScene(copied.0,template:custom,copy:false)) == nil,
              "incompatible edits do not replace the saved binding")
        var pinned = SceneConfig(name:"editor",ids:[a.id])
        let savedScene = try restarted.saveScene(pinned,template:custom,copy:false)
        check(restarted.value.affected(a.id).contains("editor"),"settings list affected scenes")
        try restarted.save(a,key:"",delete:true)
        check((try? restarted.value.resolve(savedScene.0)) == nil,"deleted model suspends the saved scene")
        pinned.ids = [b.id]
        let rebound = try restarted.saveScene(pinned,template:custom,copy:false)
        check(try restarted.value.resolve(rebound.0).0 == [b],"rebind before next request")
        restarted.update { $0.active = pinned.id }
        let firstRead = Session(.read,restarted)
        firstRead.override = ["apple"]
        check(Session(.read,restarted).ids == [b.id],"temporary override ends with first selection")
        func webAncestor(_ roles: [String?]) -> Int? {
            Selection.webArea(from:0,role:{ roles[$0] },parent:{ $0 + 1 < roles.count ? $0 + 1 : nil })
        }
        check(webAncestor(["AXStaticText","AXGroup","AXWebArea","AXWebArea"]) == 2,
              "only the nearest web area owns a paragraph selection")
        check(webAncestor(["AXWebArea"]) == 0, "web content can have direct focus")
        for barrier in ["AXTextField","AXTextArea","AXComboBox","AXButton","AXWindow",nil] {
            check(webAncestor(["AXGroup",barrier,"AXWebArea"]) == nil,
                  "web selection cannot cross an input, control or protected ancestor")
        }
        check(Selection.webArea(from:0,role:{ _ in "AXGroup" },parent:{ $0 }) == nil,
              "cyclic web parents stop at the traversal limit")
        let original = Snapshot(pid:1,title:"A",range:NSRange(location:2,length:1),selection:"x",value:"a x")
        for other in [Snapshot(pid:2,title:"A",range:original.range,selection:"x",value:"a x"),
                      Snapshot(pid:1,title:"B",range:original.range,selection:"x",value:"a x"),
                      Snapshot(pid:1,title:"A",range:original.range,selection:"x",value:"b x"),
                      Snapshot(pid:1,title:"A",range:NSRange(location:0,length:1),selection:"x",value:"a x")] {
            check(!original.matches(other),"replacement change rejected")
        }
        check(Region.flipped(CGRect(x:10,y:20,width:30,height:40),height:200).minY == 140,"screen-local crop conversion")
        let board = Board(store)
        var autoWrites = 0
        board.onReady = { _ in autoWrites += 1 }
        func request(_ models: [Model],reuse: Bool = false) {
            board.request(text:sample,direction:direction,models:models,prompt:prompt,automatic:true,reuse:reuse)
        }
        request([.apple])
        let stale = board.cards[0]
        request([.apple])
        let new = board.cards[0]
        board.receive(stale.attempt,.ready,"stale")
        check(board.cards[0].output.isEmpty,"old run ignored")
        board.receive(new.attempt,.loading,"partial")
        check(autoWrites == 0,"no partial write")
        board.stop(new.id)
        board.receive(new.attempt,.ready,"late")
        check(!board.cards[0].complete && autoWrites == 0,"stop rejects late completion")
        board.retry(new)
        board.receive(new.attempt,.ready,"stale")
        check(board.cards[0].output.isEmpty,"old retry ignored")
        board.clear()
        board.receive(new.attempt,.ready,"late")
        check(board.cards.isEmpty,"dismiss stays closed")
        request([a])
        check(board.cards.isEmpty && board.pending.count == 1,"consent gate")
        board.decline()
        request([a])
        board.approve()
        try await waitFor { board.cards[0].complete }
        check(board.cards[0].output == "你好" && autoWrites == 1,"stream ended and complete")
        request([b,a],reuse:true)
        board.decline()
        check(board.cards.count == 1,"declined comparison preserves previous")
        request([b,a],reuse:true)
        board.approve()
        check(board.cards.map(\.id) == [b.id,a.id] && board.cards[1].complete,"only new model requested")
        try await waitFor { !board.cards[0].phase.busy }
        check(!board.cards[0].complete,"rate limit")
        board.retry(board.cards[0])
        try await waitFor { board.cards[0].complete }
        check(board.cards.map(\.output) == ["slow","你好"] && autoWrites == 1,"single retry, manual comparison")
        let cancel = model("cancel")
        request([cancel,model("broken"),model("auth"),model("redirect")])
        board.approve()
        try await waitFor { !board.cards.dropFirst().contains { $0.phase.busy } }
        board.stop(cancel.id)
        try await Task.sleep(for:.milliseconds(1150))
        check(board.cards[0].phase == .stopped,"cancel independent card")
        for (i,word) in ["中断","鉴权","重定向"].enumerated() {
            if case .failed(let reason) = board.cards[i+1].phase { check(reason.contains(word),word) }
            else { check(false,word) }
        }
        check(autoWrites == 1 && !board.cards.contains(where:\.complete),"failures cannot write")
        do {
            let timeout = Job(model:model("timeout"),text:sample,direction:direction,prompt:prompt)
            _ = try await Client.translate(timeout,key:"",timeout:0.25) { _ in }
            check(false,"timeout")
        } catch { check(error.localizedDescription.contains("超时"),"timeout with retry message") }
        let data = defaults.data(forKey:"settings")!
        check(!String(decoding:data,as:UTF8.self).contains(sample),"no source retained")
        print("Passed \(passed) checks")
    }
}
