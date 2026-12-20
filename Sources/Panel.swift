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
                    Label(L("consent.title"),systemImage:"hand.raised").font(.headline)
                    ForEach(board.pending,id:\.model.id) { job in
                        Text("\(job.model.name)  ·  \(job.model.destination)").font(.callout).textSelection(.enabled)
                    }
                    Text(L("consent.body")).foregroundStyle(.secondary)
                    HStack {
                        Button(L("cancel")) { board.decline() }
                        Button(L("consent.approve")) { board.approve() }.buttonStyle(.borderedProminent)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(5)
            }
        }
        if !board.error.isEmpty { Text(board.error).foregroundStyle(.orange) }
        if board.cards.count > 1 && board.cards.contains(where: { $0.phase.busy }) {
            Button(L("stop.all")) { board.stopAll() }
        }
        let columns = wide ? min(2,board.cards.count) : 1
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
                if card.phase.busy { Button(L("stop")) { board.stop(card.id) } }
                if card.complete {
                    Button(copied == card.attempt ? L("copied") : L("copy")) { copyText(card.output); copied = card.attempt }
                    if let replace { Button(L("replace.confirm")) { replace(card) }.buttonStyle(.borderedProminent) }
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
            case .loading: HStack { ProgressView().controlSize(.small); Text(L("translating")).foregroundStyle(.secondary) }
            case .failed(let reason): Text(reason).foregroundStyle(.orange)
            case .stopped: Text(L("stopped")).foregroundStyle(.secondary)
            default: EmptyView()
            }
            if !card.phase.busy && !card.complete {
                HStack {
                    Button(L("retry")) { board.retry(card) }
                    if let settings { Button(L("model.settings")) { settings() } }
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
                Text(state.action.title).font(.headline)
                Spacer()
                Button { app.preferences(0) } label: { Image(systemName:"gearshape") }.help(L("settings"))
                Button { state.pinned.toggle() } label: { Image(systemName:state.pinned ? "pin.fill" : "pin") }
                    .help(state.pinned ? L("unpin") : L("pin"))
                Button { app.dismiss() } label: { Image(systemName:"xmark.circle.fill") }.help(L("close"))
            }.buttonStyle(.plain).font(.system(size:15))
            Divider()
            GeometryReader { bounds in
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        if !state.notice.isEmpty { Text(state.notice).font(.body).fixedSize(horizontal:false,vertical:true) }
                        if state.recognizing { ProgressView(L("ocr.busy")) }
                        else if state.permission || state.action == .extract || (state.text.isEmpty && state.action != .input && state.action != .capture) {
                            fallback
                        } else if state.action == .capture && state.text.isEmpty && !state.notice.isEmpty { fallback }
                        else { content(bounds.size.width) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                }
            }
        }
        .padding(16).background(.regularMaterial)
        .environment(\.locale,Locale(identifier:Interface.language))
        .onChange(of:store.value.languagePair) { board.clear() }
        .onChange(of:store.value.models) { board.clear() }
        .onChange(of:store.value.scenes) { board.clear() }
        .onChange(of:store.value.prompts) { board.clear() }
        .onChange(of:store.value.global) { board.clear() }
    }
    var fallback: some View {
        HStack {
            if state.permission { Button(L("permissions.open")) { app.preferences(4) } }
            if state.action != .extract || state.notice != L("copied") {
                let shot = state.action == .capture || state.action == .extract
                Button(shot ? L("ocr.retry") : L("action.capture")) { app.perform(shot ? state.action : .capture) }
                Button(L("action.input")) { app.perform(.input) }
            }
        }
    }
    @ViewBuilder func content(_ width: CGFloat) -> some View {
        let direction = board.cards.first?.job.direction ?? board.pending.first?.direction
        HStack {
            language($state.source,automatic:direction.map { Direction.name($0.source) + L("auto.suffix") } ?? L("auto.source"))
            Image(systemName:"arrow.right").foregroundStyle(.secondary)
            language($state.destination,automatic:direction.map { Direction.name($0.target) + L("auto.suffix") } ?? L("auto.target"))
            Spacer()
            Button(state.action == .input && board.cards.isEmpty ? L("translate") : L("translate.again")) {
                state.translate()
            }.buttonStyle(.borderedProminent)
        }
        if canEdit {
            Editor(text:Binding(get:{ state.text },set:{ state.text = $0; board.clear(); state.notice = "" }),
                   focus:state.action == .input) { state.translate() }
                .frame(height:88).clipShape(RoundedRectangle(cornerRadius:9))
            if state.action == .input {
                Text(L("input.hint")).font(.caption).foregroundStyle(.secondary)
            } else {
                Text(L("ocr.hint"))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
        HStack {
            Picker(L("scene"),selection:Binding(get:{ state.sceneID },set:{ state.sceneID = $0; state.override = nil; board.disarm() })) {
                ForEach(store.value.scenes) { Text($0.name).tag($0.id) }
            }.labelsHidden()
            Menu {
                Button(L("scene.use")) { state.override = nil; board.disarm() }
                ForEach(store.value.models.filter(\.enabled)) { m in
                    Button(m.name) { state.override = [m.id]; board.disarm() }
                }
            } label: {
                Text(state.ids.count > 1 ? L("model.count", String(state.ids.count)) : store.value.models.first { $0.id == state.ids.first }?.name ?? L("model.choose"))
            }
            Button(L("compare")) { board.disarm()
                choices = state.ids.filter { id in store.value.models.contains { $0.id == id && $0.enabled } }
                comparing = true }
                .popover(isPresented:$comparing) {
                    VStack(alignment:.leading,spacing:10) {
                        Text(L("compare.order")).font(.headline)
                        ScrollView { VStack(alignment:.leading,spacing:10) { CheckModels(models:store.value.models,ids:$choices) } }.frame(height:150)
                        HStack {
                            Button(L("model.add")) { comparing = false; app.preferences(2) }
                            Spacer()
                            Button(L("apply")) { state.override = choices; comparing = false }.disabled(choices.count < 2)
                        }
                    }.padding().frame(width:350)
                }
        }
        if let scene = state.scene {
            if let resolved = try? store.value.resolve(scene,override:state.override) {
                if !board.cards.isEmpty && (board.cards.map(\.id) != state.ids || board.cards.first?.job.prompt != resolved.1) {
                    Text(L("scene.changed")).foregroundStyle(.secondary)
                }
                Text(resolved.0.map { "\($0.name) · \($0.destination)" }.joined(separator:"\n"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Button(L("scene.configure")) { app.preferences(3) }
            }
        }
        if state.action == .replace && state.target == nil && state.notice.isEmpty { Text(L("write.copy")) }
        Results(board:board,wide:width >= 760,settings:{ app.preferences(2) },replace:state.target == nil ? nil : { state.replace($0) })
        if !canEdit {
            DisclosureGroup(L("original"),isExpanded:$state.expanded) {
                Text(state.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }
        } else {
            HStack {
                Button(L("try.read")) { app.perform(.read) }
                Button(L("action.capture")) { app.perform(.capture) }
                Button(L("ocr.only")) { app.perform(.extract) }
            }.buttonStyle(.link).controlSize(.small)
        }
    }
    func language(_ value: Binding<String>, automatic: String) -> some View {
        Picker(automatic,selection:Binding(get:{ value.wrappedValue },set:{ value.wrappedValue = $0; board.clear() })) {
            Text(automatic).tag("")
            ForEach(Direction.languages,id:\.self) { Text(Direction.name($0)).tag($0) }
        }.labelsHidden()
    }
}
