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
                    Section("\(L("app.name"))  \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")") {
                        Toggle(L("login"),isOn:Binding(get:{ login },set:{ enabled in
                            do {
                                if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                login = SMAppService.mainApp.status == .enabled
                                message = enabled && !login ? L("login.approve") : ""
                            } catch { message = L("login.failed") }
                        }))
                        if !message.isEmpty { Text(message) }
                        Toggle(L("direct"),isOn:Binding(get:{ store.value.direct },set:{ enabled in
                            store.update { $0.direct = enabled }
                        })).disabled(!store.value.replaced)
                        Text(L("direct.hint")).foregroundStyle(.secondary)
                    }
                    LanguageSettings(store:store)
                    Section(L("privacy")) {
                        Text(L("privacy.hint"))
                        Button(L("privacy.clear")) { store.update { $0.approved.removeAll() }; app.session?.board.clear() }
                    }
                }.formStyle(.grouped).tabItem { Label(L("general"),systemImage:"gearshape") }.tag(0)
                Form {
                    ForEach(Action.allCases) { action in
                        KeyRow(app:app,action:action,shortcut:store.value.shortcuts[action.rawValue] ?? Shortcut(letter:action.letter))
                    }
                }.formStyle(.grouped).tabItem { Label(L("shortcuts"),systemImage:"keyboard") }.tag(1)
                ModelSettings(app:app,store:store,board:Board(store))
                    .tabItem { Label(L("models"),systemImage:"cpu") }.tag(2)
                SceneSettings(store:store,board:Board(store))
                    .tabItem { Label(L("scenes"),systemImage:"text.bubble") }.tag(3)
                PermissionsView().tabItem { Label(L("permissions"),systemImage:"lock.shield") }.tag(4)
            }
        }.padding(16).frame(minWidth:785,minHeight:580)
        .id(store.interfaceLanguage)
        .environment(\.locale,Locale(identifier:Interface.language))
    }
}
struct LanguageSettings: View {
    @ObservedObject var store: Store
    var body: some View {
        let pair = store.value.languages
        Section(L("languages")) {
            Picker(L("interface"),selection:Binding(get:{ store.interfaceLanguage },set:store.setInterface)) {
                Text(L("system")).tag("")
                ForEach(Interface.choices,id:\.self) { tag in Text(Interface.names[tag] ?? tag).tag(tag) }
            }
            Picker(L("primary"),selection:Binding(get:{ pair.primary },set:{ code in
                store.update { $0.languagePair = pair.changing(primary:code) }
            })) {
                ForEach(Direction.languages,id:\.self) { Text(Direction.name($0)).tag($0) }
            }
            Picker(L("secondary"),selection:Binding(get:{ pair.secondary },set:{ code in
                store.update { $0.languagePair = LanguagePair(primary:pair.primary,secondary:code) }
            })) {
                ForEach(Direction.languages.filter { $0 != pair.primary },id:\.self) { Text(Direction.name($0)).tag($0) }
            }
            Text(L("direction.hint")).foregroundStyle(.secondary)
        }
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
            Section("\(L("access")) · \(ax ? L("allowed") : L("denied"))") {
                Text(L("access.hint"))
                if !ax {
                    Text(L("access.restart"))
                    Text(Bundle.main.bundlePath).font(.caption).textSelection(.enabled)
                }
                Button(L("access.open")) {
                    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
                    open("Accessibility")
                }
            }
            Section("\(L("screen")) · \(screen ? L("allowed") : L("denied"))") {
                Text(L("screen.hint"))
                Button(L("screen.open")) { _ = CGRequestScreenCaptureAccess(); open("ScreenCapture") }
            }
            Button(L("permissions.check"),action:check)
        }.formStyle(.grouped).onAppear(perform:check)
            .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in check() }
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
                Toggle(action.title,isOn:$shortcut.enabled).frame(width:185,alignment:.leading)
                Toggle("⌃",isOn:$shortcut.control)
                Toggle("⌥",isOn:$shortcut.option)
                Toggle("⇧",isOn:$shortcut.shift)
                Toggle("⌘",isOn:$shortcut.command)
                Picker("",selection:$shortcut.letter) {
                    ForEach(HotKeys.letters,id:\.self) { Text($0).tag($0) }
                }.frame(width:85)
                Spacer()
                Button(L("save")) {
                    if app.store.value.shortcuts[action.rawValue] == shortcut && app.conflicts[action] == nil { status = L("saved"); return }
                    do {
                        if shortcut.enabled && app.store.value.shortcuts.contains(where:{ $0.key != action.rawValue && $0.value == shortcut }) {
                            throw Problem(L("shortcut.duplicate"))
                        }
                        try app.hotKeys.bind(action,shortcut)
                        app.conflicts[action] = nil
                        app.store.update { $0.shortcuts[action.rawValue] = shortcut }
                        status = L("saved")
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
            status = delete ? L("deleted") : L("saved")
        } catch { status = error.localizedDescription }
    }
    var body: some View {
        HStack(alignment:.top) {
            VStack(alignment:.leading) {
                List(store.value.models) { model in
                    Button { select(model) } label: {
                        VStack(alignment:.leading) {
                            Text(model.name).fontWeight(draft.id == model.id ? .bold : .regular)
                            Text(!model.enabled ? L("disabled") : (store.value.global == model.id ? L("global") : model.model)).font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Button(L("deepseek.add")) { select(.deepSeek) }
                Button(L("model.custom")) { select(Model()) }
            }.frame(width:175)
            Form {
                if draft.local {
                    Text(L("apple.hint"))
                } else {
                    Section(L("compatibility")) {
                        TextField(L("model.name"),text:$draft.name)
                        TextField("Base URL",text:$draft.base,prompt:Text("https://example.com/v1"))
                        TextField(L("model.id"),text:$draft.model)
                        SecureField("API Key",text:$key,prompt:Text(saved?.credential != nil && saved?.endpoint == draft.endpoint && !clear ? L("key.keep") : L("key.optional")))
                        if saved?.credential != nil {
                            if saved?.endpoint == draft.endpoint { Toggle(L("key.clear"),isOn:$clear) }
                            else { Text(L("key.changed")).foregroundStyle(.orange) }
                        }
                        Toggle(L("stream"),isOn:$draft.stream)
                        Toggle(L("enable"),isOn:$draft.enabled)
                    }
                    HStack {
                        Button(L("model.save")) {
                            deleting = false
                            if saved?.enabled == true && !draft.enabled && !affected.isEmpty { confirm = true } else { save(false) }
                        }.buttonStyle(.borderedProminent)
                        if saved != nil { Button(L("delete"),role:.destructive) { deleting = true; confirm = true } }
                    }
                }
                if saved?.enabled == true {
                    Button(L("global.set")) { store.update { $0.global = draft.id }; status = L("global.changed") }
                        .disabled(saved != draft || store.value.global == draft.id)
                }
                if !status.isEmpty { Text(status) }
                if !affected.isEmpty { Text(L("bindings") + affected.joined(separator:", ")) }
                Section(L("connection")) {
                    Text(draft.destination).textSelection(.enabled)
                    Text(sample)
                    Button(L("test.sample")) {
                        do {
                            try draft.validate()
                            let model = draft.updated(from:saved,newKey:"",removeKey:clear)
                            board.request(text:sample,direction:Direction(sample,source:"en",pair:store.value.languages),models:[model],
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
        .alert(deleting ? L("model.delete") : L("model.disable"),isPresented:$confirm) {
            Button(L("cancel"),role:.cancel) {}
            Button(L("rebind")) { app.tab = 3 }
            Button(L("confirm"),role:.destructive) { save(deleting) }
        } message: { Text(affected.isEmpty ? L("key.remove") : L("bindings.paused", affected.joined(separator:", "))) }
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
    var direction: Direction { Direction(sample,source:"en",pair:store.value.languages) }
    func select(_ scene: SceneConfig) {
        draft = scene
        prompt = store.value.prompts.first { $0.id == draft.prompt } ?? Prompt.defaults[0]
        status = ""
        board.clear()
    }
    func checked() throws -> [Model] {
        guard !draft.name.clean.isEmpty, !prompt.name.clean.isEmpty else { throw Problem(L("scene.missing")) }
        return try store.value.resolve(draft,prompt:prompt).0
    }
    func save(copy: Bool) {
        do {
            let saved = try store.saveScene(draft,template:prompt,copy:copy)
            draft = saved.0
            prompt = saved.1
            savedScene = draft
            savedPrompt = prompt
            status = L("saved")
        } catch { status = error.localizedDescription }
    }
    func edited() {
        board.clear()
        if status != L("saved") || savedPrompt != prompt || savedScene != draft { status = "" }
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
                Button(L("scene.new")) { select(SceneConfig(name:L("scene.untitled"))) }
                Button(L("scene.copy")) { draft.id = UUID().uuidString; draft.name += L("duplicate"); status = L("scene.unsaved") }
                Button(L("scene.delete"),role:.destructive) { remove = true }.disabled(draft.builtin)
            }.frame(width:155)
            VStack {
                Form {
                    Section(L("scene.model")) {
                        TextField(L("name"),text:$draft.name).disabled(draft.builtin)
                        Toggle(L("global.follow"),isOn:$draft.follow)
                        if !draft.follow {
                            CheckModels(models:store.value.models,ids:$draft.ids)
                            if draft.ids.contains(where: { id in !store.value.models.contains(where: { $0.id == id && $0.enabled }) }) {
                                Button(L("bindings.remove")) { draft.ids.removeAll { id in !store.value.models.contains { $0.id == id && $0.enabled } } }
                            }
                        }
                    }
                    Section(L("prompt.apple")) {
                        HStack {
                            Menu(prompt.name.isEmpty ? L("prompt.pick") : prompt.name) {
                                ForEach(store.value.prompts) { template in Button(template.name) { prompt = template } }
                            }
                            Button(L("new")) { prompt = Prompt(name:L("prompt.new"),body:"{{text}}") }
                            Button(L("prompt.restore")) { prompt = Prompt.defaults[0] }
                        }
                        TextField(L("prompt.name"),text:$prompt.name)
                        TextEditor(text:$prompt.body).font(.body).frame(minHeight:80)
                        HStack {
                            ForEach(Prompt.variables,id:\.self) { variable in Button(variable) { prompt.body += variable } }
                        }
                        Button(L("prompt.reset")) {
                            let id = SceneConfig.presets.first { $0.id == draft.id }?.prompt ?? "translate"
                            prompt = Prompt.defaults.first { $0.id == id } ?? Prompt.defaults[0]
                        }
                    }
                    Section(L("preview")) {
                        Text((try? prompt.expand(sample,direction)) ?? L("variables.fix")).textSelection(.enabled)
                        if let models = try? checked() {
                            ForEach(models) { m in Text(m.name + " · " + m.destination).font(.caption) }
                            Button(L("test.run")) { board.request(text:sample,direction:direction,models:models,prompt:prompt) }
                        } else {
                            Text(validation).foregroundStyle(.orange)
                        }
                        Results(board:board)
                    }
                }.formStyle(.grouped)
                HStack {
                    Text(status).foregroundStyle(.secondary)
                    Spacer()
                    Button(L("template.copy")) { save(copy:true) }
                    Button(L("scene.save")) { save(copy:false) }.buttonStyle(.borderedProminent)
                }
            }
        }
        .onChange(of:draft) { edited() }
        .onChange(of:prompt) { edited() }
        .onChange(of:store.value.models) { board.clear() }
        .onDisappear { board.clear() }
        .onAppear { if let scene = store.value.scenes.first(where:{ $0.id == store.value.active }) { select(scene) } }
        .alert(L("scene.remove"),isPresented:$remove) {
            Button(L("cancel"),role:.cancel) {}
            Button(L("delete"),role:.destructive) {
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
