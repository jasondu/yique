import Foundation
import NaturalLanguage

let sample = "Could you check this again?"
struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func identical(_ other: String) -> Bool { utf8.elementsEqual(other.utf8) }
}

struct Direction: Equatable {
    static let languages = ["zh-Hans","en","ja","ko","fr","de","es","it","pt","ru","ar","zh-Hant","nl","vi","th","id","pl","tr","uk","hi"]
    static func name(_ code: String) -> String {
        if code.isEmpty { return "自动" }
        if code == "zh-Hans" { return "简体中文" }
        if code == "zh-Hant" { return "繁体中文" }
        return Locale(identifier: "zh_CN").localizedString(forLanguageCode: code) ?? code
    }
    let source: String
    let target: String
    init(_ text: String, source: String = "", target: String = "") {
        let detected = source.isEmpty ? Self.detect(text) : source
        self.source = detected
        self.target = target.isEmpty ? (detected.hasPrefix("zh") ? "en" : "zh-Hans") : target
    }
    private static func detect(_ text: String) -> String {
        let guess = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
        if let guess, ["ja","ko","zh-Hant"].contains(guess) { return guess }
        if text.range(of: "[一-鿿]", options: .regularExpression) != nil { return "zh-Hans" }
        if text.count < 12 && text.allSatisfy({ $0.isASCII }) { return "en" }
        return guess ?? "en"
    }
}

struct Prompt: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var body: String
    static let variables = ["{{text}}","{{source_lang}}","{{target_lang}}"]
    static let defaults = [
        Prompt(id:"translate", name:"普通翻译", body:"将以下内容从 {{source_lang}} 翻译为 {{target_lang}}。只输出自然的译文。\n{{text}}"),
        Prompt(id:"polish", name:"润色", body:"请用{{target_lang}}润色以下文字，保持原意，只输出润色结果。\n{{text}}"),
        Prompt(id:"grammar", name:"语法纠正", body:"纠正以下{{source_lang}}文本的语法，用{{target_lang}}解释原因。\n{{text}}"),
        Prompt(id:"word", name:"单词解释", body:"用{{target_lang}}解释下列词的含义、词性和用法，给出例句。\n{{text}}"),
        Prompt(id:"code", name:"技术翻译", body:"将以下内容从 {{source_lang}} 翻译为 {{target_lang}}。保留代码、路径、API 名和错误码，只输出译文。\n{{text}}"),
        Prompt(id:"mail", name:"商务邮件", body:"将以下内容写成礼貌简洁的{{target_lang}}商务邮件。只输出正文。\n{{text}}")
    ]
    func expand(_ text: String, _ direction: Direction) throws -> String {
        let values = [text,Direction.name(direction.source),Direction.name(direction.target)]
        var rest = body[...], result = "", found = false
        while let i = rest.firstIndex(where: { $0 == "{" || $0 == "}" }) {
            result += rest[..<i]
            let p = body.distance(from: body.startIndex, to: i) + 1
            guard let k = Self.variables.firstIndex(where: { rest[i...].hasPrefix($0) }) else {
                throw Problem("第 \(p) 个字符处有未知变量或括号未闭合")
            }
            result += values[k]
            found = found || k == 0
            rest = rest[i...].dropFirst(Self.variables[k].count)
        }
        guard found else { throw Problem("模板末尾（第 \(body.count + 1) 位）缺少 {{text}}") }
        return result + rest
    }
}

struct Model: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name = ""
    var base = ""
    var model = ""
    var stream = true
    var enabled = true
    var credential: String?
    static let apple = Model(id:"apple", name:"Apple 本地翻译")
    static var deepSeek: Self { Model(name:"DeepSeek", base:"https://api.deepseek.com", model:"deepseek-flash") }
    var local: Bool { id == Self.apple.id }
    var endpoint: URL? {
        guard !local, var parts = URLComponents(string: base.clean),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let scheme = parts.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && Self.loopback(host)),
              let url = parts.url, url.host?.lowercased() == host.trimmingCharacters(in:CharacterSet(charactersIn:"[]")),
              (1...65535).contains(parts.port ?? 443) else { return nil }
        while parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath.removeLast() }
        parts.percentEncodedPath += "/chat/completions"
        return parts.url
    }
    static func loopback(_ host: String) -> Bool {
        if ["localhost","[::1]","::1"].contains(host) { return true }
        let octets = host.components(separatedBy: ".")
        return octets.count == 4 && octets[0] == "127" && octets.allSatisfy { UInt8($0).map(String.init) == $0 }
    }
    var destination: String {
        if local { return "本机 · Apple（仅普通翻译）" }
        guard let endpoint else { return "地址无效" }
        return "\(Self.loopback(endpoint.host?.lowercased() ?? "") ? "本机" : "在线") · \(endpoint.absoluteString) · \(model)"
    }
    func validate() throws {
        if local { return }
        guard endpoint != nil else { throw Problem("请填写有效的 HTTPS Base URL，只有本机回环地址允许 HTTP。不要包含凭据、查询或片段。") }
        guard !name.clean.isEmpty, !model.clean.isEmpty else { throw Problem("请填写显示名称与模型 ID") }
    }
    func updated(from previous: Model?, newKey: String, removeKey: Bool) -> Self {
        var result = self
        result.credential = previous?.endpoint == endpoint && !removeKey ? previous?.credential : nil
        if !newKey.isEmpty { result.credential = UUID().uuidString }
        return result
    }
}

struct SceneConfig: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var follow = false
    var ids: [String] = []
    var prompt = "translate"
    static let presets = [
        SceneConfig(id:"daily", name:"日常翻译", follow:true),
        SceneConfig(id:"tech", name:"技术翻译", prompt:"code"),
        SceneConfig(id:"business", name:"商务邮件", prompt:"mail")
    ]
    var builtin: Bool { Self.presets.contains { $0.id == id } }
}

enum Action: String, CaseIterable, Codable, Identifiable {
    case read = "划词翻译", capture = "截图翻译", input = "输入翻译", extract = "提取文字", replace = "选区替换"
    var id: String { rawValue }
    var letter: String {
        switch self {
        case .read: return "D"
        case .capture: return "S"
        case .input: return "A"
        case .extract: return "C"
        case .replace: return "R"
        }
    }
}
struct Shortcut: Codable, Equatable {
    var letter: String
    var option = true, command = false, control = false, shift = false, enabled = true
    var label: String {
        enabled ? (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + letter : "已停用"
    }
}

struct Preferences: Codable {
    var models: [Model] = [.apple]
    var scenes = SceneConfig.presets
    var prompts = Prompt.defaults
    var global = "apple", active = "daily"
    var approved: Set<String> = []
    var shortcuts = Dictionary(uniqueKeysWithValues: Action.allCases.map { ($0.rawValue,Shortcut(letter:$0.letter)) })
    var tried = false, replaced = false, direct = false

    func affected(_ id: String) -> [String] {
        (global == id ? ["全局默认"] : []) + scenes.filter { $0.follow ? global == id : $0.ids.contains(id) }.map(\.name)
    }
    func resolve(_ scene: SceneConfig, override: [String]? = nil, prompt: Prompt? = nil) throws -> ([Model],Prompt) {
        let ids = override ?? (scene.follow ? [global] : scene.ids)
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw Problem("请为场景选择模型，对比时选择不同模型") }
        guard let template = prompt ?? prompts.first(where: { $0.id == scene.prompt }) else { throw Problem("提示词已失效，请重新选择") }
        _ = try template.expand(sample, Direction(sample,source:"en"))
        let list = try ids.map { id in
            guard let m = models.first(where: { $0.id == id && $0.enabled }) else { throw Problem("模型已删除或停用，请在设置中重新绑定") }
            try m.validate()
            if m.local && !template.body.identical(Prompt.defaults[0].body) { throw Problem("Apple 不支持自定义提示词。请更换模型或恢复普通翻译。") }
            return m
        }
        return (list,template)
    }
}
