import SwiftUI

final class SourceEditor: NSTextView {
    var change: ((String) -> Void)?
    var submit: (() -> Void)?
    override func didChangeText() { super.didChangeText(); change?(string) }
    override func keyDown(with event: NSEvent) {
        if [36,76].contains(event.keyCode), !hasMarkedText(), !event.modifierFlags.contains(.shift) {
            submit?()
        } else { super.keyDown(with:event) }
    }
}
struct Editor: NSViewRepresentable {
    @Binding var text: String
    let focus: Bool
    let submit: () -> Void
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let field = SourceEditor(frame:scroll.bounds)
        field.isRichText = false
        field.allowsUndo = true
        field.isAutomaticQuoteSubstitutionEnabled = false
        field.isAutomaticDashSubstitutionEnabled = false
        field.font = .systemFont(ofSize:15)
        field.textContainerInset = NSSize(width:7,height:7)
        field.autoresizingMask = [.width]
        field.textContainer?.widthTracksTextView = true
        field.isVerticallyResizable = true
        field.string = text
        field.change = { text = $0 }
        field.submit = submit
        scroll.documentView = field
        if focus { DispatchQueue.main.async { field.window?.makeFirstResponder(field); field.selectAll(nil) } }
        return scroll
    }
    func updateNSView(_ view: NSScrollView,context: Context) {
        if let field = view.documentView as? SourceEditor, !field.hasMarkedText(), !field.string.identical(text) { field.string = text }
    }
}

struct CheckModels: View {
    let models: [Model]
    @Binding var ids: [String]
    var body: some View {
        ForEach(models.filter(\.enabled)) { model in
            Toggle(isOn:Binding(get:{ ids.contains(model.id) },set:{ enabled in
                if enabled { ids.append(model.id) } else { ids.removeAll { $0 == model.id } }
            })) {
                VStack(alignment:.leading) {
                    Text(model.name)
                    Text(model.destination).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
            }.toggleStyle(.checkbox)
        }
    }
}

struct Results: View {
    @ObservedObject var board: Board
    var wide = false
    var settings: (() -> Void)?
    var replace: ((Card) -> Void)?
    @State private var copied: UUID?
    var body: some View {
        if !board.pending.isEmpty {
            GroupBox {
                VStack(alignment:.leading,spacing:8) {
                    Label("确认本次接收方",systemImage:"hand.raised").font(.headline)
                    ForEach(board.pending,id:\.model.id) { job in
                        Text("\(job.model.name)  ·  \(job.model.destination)").font(.callout).textSelection(.enabled)
                    }
                    Text("仅向所选服务发送本次文字、语言和适用提示词。截图留在本机。多个模型可能分别计费。").foregroundStyle(.secondary)
                    HStack {
                        Button("取消") { board.decline() }
                        Button("同意并翻译") { board.approve() }.buttonStyle(.borderedProminent)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
        }
        if !board.error.isEmpty { Text(board.error).foregroundStyle(.orange) }
        if board.cards.count > 1 && board.cards.contains(where: { $0.phase.busy }) {
            Button("全部停止") { board.stopAll() }
        }
        let columns = wide ? min(3,board.cards.count) : 1
        if !board.cards.isEmpty {
            Grid(alignment:.topLeading,horizontalSpacing:12,verticalSpacing:12) {
                ForEach(0..<((board.cards.count+columns-1)/columns),id:\.self) { row in
                    GridRow {
                        ForEach(Array(board.cards.dropFirst(row*columns).prefix(columns))) { card in
                            result(card).id(card.attempt)
                        }
                    }
                }
            }
        }
    }
    func result(_ card: Card) -> some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(card.job.model.name).font(.headline).lineLimit(1)
                Spacer()
                if card.phase.busy { Button("停止") { board.stop(card.id) } }
                if card.complete {
                    Button(copied == card.attempt ? "已复制" : "复制") { copyText(card.output); copied = card.attempt }
                    if let replace { Button("确认替换") { replace(card) }.buttonStyle(.borderedProminent) }
                }
            }
            if card.job.model.local && card.phase.busy { AppleTask(board:board,card:card) }
            if !card.output.isEmpty {
                Group {
                    if card.complete { Text(card.output).textSelection(.enabled) }
                    else { Text(card.output) }
                }.font(.system(size:16)).lineSpacing(4)
                    .fixedSize(horizontal:false,vertical:true)
            }
            switch card.phase {
            case .loading: HStack { ProgressView().controlSize(.small); Text("翻译中…").foregroundStyle(.secondary) }
            case .failed(let reason): Text(reason).foregroundStyle(.orange)
            case .stopped: Text("已停止").foregroundStyle(.secondary)
            default: EmptyView()
            }
            if !card.phase.busy && !card.complete {
                HStack {
                    Button("重试") { board.retry(card) }
                    if let settings { Button("模型设置") { settings() } }
                }
            }
        }
        .frame(maxWidth:.infinity,alignment:.topLeading)
        .padding(14).background(.background,in:RoundedRectangle(cornerRadius:12))
    }
}

struct PanelView: View {
    let app: App
    @ObservedObject var state: Session
    @ObservedObject var board: Board
    @ObservedObject var store: Store
    @State var comparing = false
    @State var choices: [String] = []
    private var canEdit: Bool { state.action == .input || state.action == .capture }
    var body: some View {
        VStack(spacing:10) {
            HStack {
                Image(systemName:"bird.fill").foregroundStyle(.teal)
                Text(state.action.rawValue).font(.headline)
                Spacer()
                Button { app.preferences(0) } label: { Image(systemName:"gearshape") }.help("设置")
                Button { state.pinned.toggle() } label: { Image(systemName:state.pinned ? "pin.fill" : "pin") }
                    .help(state.pinned ? "取消固定" : "固定窗口")
                Button { app.dismiss() } label: { Image(systemName:"xmark.circle.fill") }.help("关闭")
            }.buttonStyle(.plain).font(.system(size:15))
            Divider()
            GeometryReader { bounds in
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        if !state.notice.isEmpty { Text(state.notice).font(.body).fixedSize(horizontal:false,vertical:true) }
                        if state.recognizing { ProgressView("本机识别中…") }
                        else if state.permission || state.action == .extract || (state.text.isEmpty && state.action != .input && state.action != .capture) {
                            fallback
                        } else if state.action == .capture && state.text.isEmpty && !state.notice.isEmpty { fallback }
                        else { content(bounds.size.width) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .padding(16).background(.regularMaterial)
        .onChange(of:store.value.models) { board.clear() }
        .onChange(of:store.value.scenes) { board.clear() }
        .onChange(of:store.value.prompts) { board.clear() }
        .onChange(of:store.value.global) { board.clear() }
    }
    var fallback: some View {
        HStack {
            if state.permission { Button("前往授权") { app.preferences(4) } }
            if state.action != .extract || state.notice != "已复制" {
                let shot = state.action == .capture || state.action == .extract
                Button(shot ? "重新框选" : "截图翻译") { app.perform(shot ? state.action : .capture) }
                Button("输入翻译") { app.perform(.input) }
            }
        }
    }
    @ViewBuilder func content(_ width: CGFloat) -> some View {
        let direction = board.cards.first?.job.direction ?? board.pending.first?.direction
        HStack {
            language($state.source,automatic:direction.map { Direction.name($0.source) + "（自动）" } ?? "自动识别")
            Image(systemName:"arrow.right").foregroundStyle(.secondary)
            language($state.destination,automatic:direction.map { Direction.name($0.target) + "（自动）" } ?? "自动目标")
            Spacer()
            Button(state.action == .input && board.cards.isEmpty ? "翻译 ↵" : "重新翻译") {
                state.translate()
            }.buttonStyle(.borderedProminent)
        }
        if canEdit {
            Editor(text:Binding(get:{ state.text },set:{ state.text = $0; board.clear(); state.notice = "" }),
                   focus:state.action == .input) { state.translate() }
                .frame(height:88).clipShape(RoundedRectangle(cornerRadius:9))
            if state.action == .input {
                Text("回车翻译   ·   ⇧ 回车换行").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("请核对识别出的表情和符号。可编辑上方原文，按回车重新翻译。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
        HStack {
            Picker("场景",selection:Binding(get:{ state.sceneID },set:{ state.sceneID = $0; state.override = nil; board.disarm() })) {
                ForEach(store.value.scenes) { Text($0.name).tag($0.id) }
            }.labelsHidden()
            Menu {
                Button("使用场景绑定") { state.override = nil; board.disarm() }
                ForEach(store.value.models.filter(\.enabled)) { m in
                    Button(m.name) { state.override = [m.id]; board.disarm() }
                }
            } label: {
                Text(state.ids.count > 1 ? "\(state.ids.count) 个模型" : store.value.models.first { $0.id == state.ids.first }?.name ?? "选择模型")
            }
            Button("对比") { board.disarm()
                choices = state.ids.filter { id in store.value.models.contains { $0.id == id && $0.enabled } }
                comparing = true }
                .popover(isPresented:$comparing) {
                    VStack(alignment:.leading,spacing:10) {
                        Text("按勾选顺序对比").font(.headline)
                        ScrollView { VStack(alignment:.leading,spacing:10) { CheckModels(models:store.value.models,ids:$choices) } }.frame(height:150)
                        HStack {
                            Button("添加模型") { comparing = false; app.preferences(2) }
                            Spacer()
                            Button("应用选择") { state.override = choices; comparing = false }.disabled(choices.count < 2)
                        }
                    }.padding().frame(width:350)
                }
        }
        if let scene = state.scene {
            if let resolved = try? store.value.resolve(scene,override:state.override) {
                if !board.cards.isEmpty && (board.cards.map(\.id) != state.ids || board.cards.first?.job.prompt != resolved.1) {
                    Text("选择已更改。下方保留原结果，点“重新翻译”应用新选择。").foregroundStyle(.secondary)
                }
                Text(resolved.0.map { "\($0.name) · \($0.destination)" }.joined(separator:"\n"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button("配置场景与提示词") { app.preferences(3) }
            }
        }
        if state.action == .replace && state.target == nil && state.notice.isEmpty { Text("无法核实输入框，仅支持复制译文。") }
        Results(board:board,wide:width >= 650,settings:{ app.preferences(2) },replace:state.target == nil ? nil : { state.replace($0) })
        if !canEdit {
            DisclosureGroup("原文",isExpanded:$state.expanded) {
                Text(state.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }
        } else {
            HStack {
                Button("尝试划词") { app.perform(.read) }
                Button("截图翻译") { app.perform(.capture) }
                Button("仅提取文字") { app.perform(.extract) }
            }.buttonStyle(.link)
        }
    }
    func language(_ value: Binding<String>, automatic: String) -> some View {
        Picker(automatic,selection:Binding(get:{ value.wrappedValue },set:{ value.wrappedValue = $0; board.clear() })) {
            Text(automatic).tag("")
            ForEach(Direction.languages,id:\.self) { Text(Direction.name($0)).tag($0) }
        }.labelsHidden()
    }
}
