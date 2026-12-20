import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var app: App
    @ObservedObject var store: Store
    @State var login = SMAppService.mainApp.status == .enabled
    @State var message = ""
    var body: some View {
        VStack {
            if !store.warning.isEmpty { Text(store.warning).foregroundStyle(.orange) }
            TabView(selection:$app.tab) {
                Form {
                    Section("译雀  \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") {
                        Toggle("登录时启动",isOn:Binding(get:{ login },set:{ enabled in
                            do {
                                if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                login = SMAppService.mainApp.status == .enabled
                                message = enabled && !login ? "请在系统设置的登录项中批准" : ""
                            } catch { message = "请将译雀放入应用程序并检查系统登录项" }
                        }))
                        if !message.isEmpty { Text(message) }
                        Toggle("单模型直接替换选区",isOn:Binding(get:{ store.value.direct },set:{ enabled in
                            store.update { $0.direct = enabled }
                        })).disabled(!store.value.replaced)
                        Text("首次成功确认替换后可开启。对比时必须手选完整译文。").foregroundStyle(.secondary)
                    }
                    Section("隐私") {
                        Text("不保存翻译历史、截图或原文日志。API Key 保存在本机钥匙串。")
                        Button("清除所有接收方确认记录") { store.update { $0.approved.removeAll() }; app.session?.board.clear() }
                    }
                }.formStyle(.grouped).tabItem { Label("常规",systemImage:"gearshape") }.tag(0)
                Form {
                    ForEach(Action.allCases) { action in
                        KeyRow(app:app,action:action,shortcut:store.value.shortcuts[action.rawValue] ?? Shortcut(letter:action.letter))
                    }
                }.formStyle(.grouped).tabItem { Label("快捷键",systemImage:"keyboard") }.tag(1)
                ModelSettings(app:app,store:store,board:Board(store))
                    .tabItem { Label("模型",systemImage:"cpu") }.tag(2)
                SceneSettings(store:store,board:Board(store))
                    .tabItem { Label("场景与提示词",systemImage:"text.bubble") }.tag(3)
                PermissionsView().tabItem { Label("系统权限",systemImage:"lock.shield") }.tag(4)
            }
        }.padding(16).frame(minWidth:735,minHeight:560)
    }
}
struct PermissionsView: View {
    @State var ax = false
    @State var screen = false
    func check() { ax = AXIsProcessTrusted(); screen = CGPreflightScreenCaptureAccess() }
    func open(_ id: String) {
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_\(id)")!)
    }
    var body: some View {
        Form {
            Section("辅助功能 · \(ax ? "已授权" : "未授权")") {
                Text("用于读取选中文字和确认后替换。输入翻译无需此权限。")
                Button("打开辅助功能设置") {
                    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                    open("Accessibility")
                }
            }
            Section("屏幕录制 · \(screen ? "已授权" : "未授权")") {
                Text("仅在框选后本机识别文字。修改权限后可能需要重新打开译雀。")
                Button("打开屏幕录制设置") { _ = CGRequestScreenCaptureAccess(); open("ScreenCapture") }
            }
            Button("重新检测",action:check)
        }.formStyle(.grouped).onAppear(perform:check)
    }
}

struct KeyRow: View {
    @ObservedObject var app: App
    let action: Action
    @State var shortcut: Shortcut
    @State var status = ""
    var body: some View {
        VStack(alignment:.leading) {
            HStack {
                Toggle(action.rawValue,isOn:$shortcut.enabled).frame(width:125,alignment:.leading)
                Toggle("⌃",isOn:$shortcut.control)
                Toggle("⌥",isOn:$shortcut.option)
                Toggle("⇧",isOn:$shortcut.shift)
                Toggle("⌘",isOn:$shortcut.command)
                Picker("",selection:$shortcut.letter) {
                    ForEach(HotKeys.letters,id:\.self) { Text($0).tag($0) }
                }.frame(width:85)
                Spacer()
                Button("保存") {
                    if app.store.value.shortcuts[action.rawValue] == shortcut && app.conflicts[action] == nil { status = "已保存"; return }
                    do {
                        if shortcut.enabled && app.store.value.shortcuts.contains(where:{ $0.key != action.rawValue && $0.value == shortcut }) {
                            throw Problem("快捷键与其他动作冲突，原绑定保持不变")
                        }
                        try app.hotKeys.bind(action,shortcut)
                        app.conflicts[action] = nil
                        app.store.update { $0.shortcuts[action.rawValue] = shortcut }
                        status = "已保存"
                    } catch { status = error.localizedDescription }
                }
            }.toggleStyle(.checkbox)
            Text(status.isEmpty ? app.conflicts[action] ?? "" : status).font(.caption)
        }
    }
}

struct ModelSettings: View {
    let app: App
    @ObservedObject var store: Store
    @StateObject var board: Board
    @State var draft = Model.deepSeek
    @State var key = ""
    @State var clear = false
    @State var status = ""
    @State var confirm = false
    @State var deleting = false
    var saved: Model? { store.value.models.first { $0.id == draft.id } }
    var affected: [String] { store.value.affected(draft.id) }
    func select(_ model: Model) { draft = model; key = ""; clear = false; status = ""; board.clear() }
    func save(_ delete: Bool) {
        do {
            try store.save(draft,key:key,clear:clear,delete:delete)
            select(delete ? Model.deepSeek : (saved ?? draft))
            status = delete ? "已删除" : "已保存"
        } catch { status = error.localizedDescription }
    }
    var body: some View {
        HStack(alignment:.top) {
            VStack(alignment:.leading) {
                List(store.value.models) { model in
                    Button { select(model) } label: {
                        VStack(alignment:.leading) {
                            Text(model.name).fontWeight(draft.id == model.id ? .bold : .regular)
                            Text(!model.enabled ? "已停用" : (store.value.global == model.id ? "全局默认" : model.model)).font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Button("＋ DeepSeek 预设") { select(.deepSeek) }
                Button("＋ 自定义服务") { select(Model()) }
            }.frame(width:175)
            Form {
                if draft.local {
                    Text("Apple 在本机翻译。仅支持普通翻译，不支持自定义提示词。")
                } else {
                    Section("OpenAI 兼容 · Chat Completions") {
                        TextField("显示名称",text:$draft.name)
                        TextField("Base URL",text:$draft.base,prompt:Text("https://example.com/v1"))
                        TextField("模型 ID",text:$draft.model)
                        SecureField("API Key",text:$key,prompt:Text(saved?.credential != nil && saved?.endpoint == draft.endpoint && !clear ? "••••••••（留空保留）" : "免鉴权可留空"))
                        if saved?.credential != nil {
                            if saved?.endpoint == draft.endpoint { Toggle("清除旧密钥",isOn:$clear) }
                            else { Text("地址已更改，旧密钥不再使用").foregroundStyle(.orange) }
                        }
                        Toggle("流式输出",isOn:$draft.stream)
                        Toggle("启用",isOn:$draft.enabled)
                    }
                    HStack {
                        Button("保存模型") {
                            deleting = false
                            if saved?.enabled == true && !draft.enabled && !affected.isEmpty { confirm = true } else { save(false) }
                        }.buttonStyle(.borderedProminent)
                        if saved != nil { Button("删除",role:.destructive) { deleting = true; confirm = true } }
                    }
                }
                if saved?.enabled == true {
                    Button("设为全局默认") { store.update { $0.global = draft.id }; status = "已更新全局默认" }
                        .disabled(saved != draft || store.value.global == draft.id)
                }
                if !status.isEmpty { Text(status) }
                if !affected.isEmpty { Text("当前绑定 · " + affected.joined(separator:"、")) }
                Section("测试连接") {
                    Text(draft.destination).textSelection(.enabled)
                    Text(sample)
                    Button("试译例句") {
                        do {
                            try draft.validate()
                            let model = draft.updated(from:saved,newKey:"",removeKey:clear)
                            board.request(text:sample,direction:Direction(sample,source:"en"),models:[model],
                                          prompt:Prompt.defaults[0],key:key.clean.isEmpty ? nil : key.clean)
                        } catch { board.error = error.localizedDescription }
                    }
                    Results(board:board)
                }
            }.formStyle(.grouped)
        }
        .onChange(of:draft) { board.clear() }
        .onChange(of:draft.base) { key = "" }
        .onChange(of:key) { board.clear() }
        .onChange(of:clear) { board.clear() }
        .onDisappear { board.clear(); key = "" }
        .alert(deleting ? "删除此模型？" : "停用此模型？",isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("先改绑") { app.tab = 3 }
            Button("确认",role:.destructive) { save(deleting) }
        } message: { Text(affected.isEmpty ? "此操作会清理对应密钥。" : "受影响的绑定将暂停请求，请重新选择模型。\(affected.joined(separator:"、"))") }
    }
}

struct SceneSettings: View {
    @ObservedObject var store: Store
    @StateObject var board: Board
    @State var draft = SceneConfig.presets[0]
    @State var prompt = Prompt.defaults[0]
    @State var status = ""
    @State var savedScene: SceneConfig?
    @State var savedPrompt: Prompt?
    @State var remove = false
    let direction = Direction(sample,source:"en")
    func select(_ scene: SceneConfig) {
        draft = scene
        prompt = store.value.prompts.first { $0.id == draft.prompt } ?? Prompt.defaults[0]
        status = ""
        board.clear()
    }
    func checked() throws -> [Model] {
        guard !draft.name.clean.isEmpty, !prompt.name.clean.isEmpty else { throw Problem("请填写场景和模板名称") }
        return try store.value.resolve(draft,prompt:prompt).0
    }
    func save(copy: Bool) {
        do {
            _ = try checked()
            if copy || !store.value.prompts.contains(prompt) { prompt.id = UUID().uuidString }
            if copy { prompt.name += " 副本" }
            draft.prompt = prompt.id
            if draft.follow { draft.ids = [] }
            store.update {
                if !$0.prompts.contains(prompt) { $0.prompts.append(prompt) }
                if let i = $0.scenes.firstIndex(where:{ $0.id == draft.id }) { $0.scenes[i] = draft }
                else { $0.scenes.append(draft) }
            }
            savedScene = draft
            savedPrompt = prompt
            status = "已保存"
        } catch { status = error.localizedDescription }
    }
    func edited() {
        board.clear()
        if status != "已保存" || savedPrompt != prompt || savedScene != draft { status = "" }
    }
    var body: some View {
        HStack(alignment:.top) {
            VStack(alignment:.leading) {
                List(store.value.scenes) { scene in
                    Button { select(scene) } label: {
                        Text(scene.name + (store.value.active == scene.id ? " ✓" : ""))
                            .fontWeight(draft.id == scene.id ? .bold : .regular)
                            .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Button("＋ 新建场景") { select(SceneConfig(name:"新场景")) }
                Button("复制场景") { draft.id = UUID().uuidString; draft.name += " 副本"; status = "编辑后请保存" }
                Button("删除场景",role:.destructive) { remove = true }.disabled(draft.builtin)
            }.frame(width:155)
            VStack {
                Form {
                    Section("场景模型") {
                        TextField("名称",text:$draft.name).disabled(draft.builtin)
                        Toggle("跟随全局默认",isOn:$draft.follow)
                        if !draft.follow {
                            CheckModels(models:store.value.models,ids:$draft.ids)
                            if draft.ids.contains(where: { id in !store.value.models.contains(where: { $0.id == id && $0.enabled }) }) {
                                Button("移除失效绑定") { draft.ids.removeAll { id in !store.value.models.contains { $0.id == id && $0.enabled } } }
                            }
                        }
                    }
                    Section("提示词 · Apple 仅支持普通翻译") {
                        HStack {
                            Menu(prompt.name.isEmpty ? "选择模板" : prompt.name) {
                                ForEach(store.value.prompts) { template in Button(template.name) { prompt = template } }
                            }
                            Button("新建") { prompt = Prompt(name:"新模板",body:"{{text}}") }
                            Button("恢复普通翻译") { prompt = Prompt.defaults[0] }
                        }
                        TextField("模板名称",text:$prompt.name)
                        TextEditor(text:$prompt.body).font(.body).frame(minHeight:80)
                        HStack {
                            ForEach(Prompt.variables,id:\.self) { variable in Button(variable) { prompt.body += variable } }
                        }
                        Button("恢复默认模板") {
                            let id = SceneConfig.presets.first { $0.id == draft.id }?.prompt ?? "translate"
                            prompt = Prompt.defaults.first { $0.id == id } ?? Prompt.defaults[0]
                        }
                    }
                    Section("例句预览") {
                        Text((try? prompt.expand(sample,direction)) ?? "请修正变量").textSelection(.enabled)
                        if let models = try? checked() {
                            ForEach(models) { m in Text(m.name + " · " + m.destination).font(.caption) }
                            Button("试跑例句") { board.request(text:sample,direction:direction,models:models,prompt:prompt) }
                        } else {
                            Text(validation).foregroundStyle(.orange)
                        }
                        Results(board:board)
                    }
                }.formStyle(.grouped)
                HStack {
                    Text(status).foregroundStyle(.secondary)
                    Spacer()
                    Button("另存模板并绑定") { save(copy:true) }
                    Button("保存场景") { save(copy:false) }.buttonStyle(.borderedProminent)
                }
            }
        }
        .onChange(of:draft) { edited() }
        .onChange(of:prompt) { edited() }
        .onChange(of:store.value.models) { board.clear() }
        .onDisappear { board.clear() }
        .onAppear { if let scene = store.value.scenes.first(where:{ $0.id == store.value.active }) { select(scene) } }
        .alert("删除自建场景？",isPresented:$remove) {
            Button("取消",role:.cancel) {}
            Button("删除",role:.destructive) {
                store.update { p in
                    p.scenes.removeAll { $0.id == draft.id && !$0.builtin }
                    if p.active == draft.id { p.active = "daily" }
                }
                select(store.value.scenes[0])
            }
        }
    }
    var validation: String {
        do { _ = try checked(); return "" } catch { return error.localizedDescription }
    }
}
