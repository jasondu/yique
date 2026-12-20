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
        if code.isEmpty { return L("auto") }
        if code == "zh-Hans" { return L("chinese.simplified") }
        if code == "zh-Hant" { return L("chinese.traditional") }
        return Locale(identifier:Interface.language).localizedString(forLanguageCode: code) ?? code
    }
    let source: String
    let target: String
    init(_ text: String, source: String = "", target: String = "", pair: LanguagePair = .standard) {
        let detected = source.isEmpty ? Self.detect(text) : source
        self.source = detected
        self.target = target.isEmpty ? pair.target(for:detected) : target
    }
    private static func detect(_ text: String) -> String {
        let trimmed = text.clean
        // Short greetings often have too little context for the system recognizer.
        switch trimmed.lowercased().trimmingCharacters(in:.punctuationCharacters) {
        case "hello", "hi", "thank you", "thanks": return "en"
        case "hola", "gracias", "buenos días": return "es"
        case "bonjour", "merci", "bonsoir": return "fr"
        case "hallo", "danke", "guten tag": return "de"
        case "ciao", "grazie": return "it"
        case "olá", "obrigado", "obrigada": return "pt"
        default: break
        }
        let guess = NLLanguageRecognizer.dominantLanguage(for:trimmed)?.rawValue
        if trimmed.range(of:"[ぁ-ヿ]",options:.regularExpression) != nil { return "ja" }
        if trimmed.range(of:"[가-힣]",options:.regularExpression) != nil { return "ko" }
        if let guess, ["ja","ko","zh-Hant"].contains(guess) { return guess }
        if trimmed.range(of:"[一-鿿]",options:.regularExpression) != nil { return "zh-Hans" }
        return guess.flatMap(LanguagePair.code) ?? guess ?? "en"
    }
}

struct Prompt: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var body: String
    static let variables = ["{{text}}","{{source_lang}}","{{target_lang}}"]
    static var defaults: [Prompt] { [
        Prompt(id:"translate", name:L("prompt.translate"), body:L("body.translate")),
        Prompt(id:"polish", name:L("prompt.polish"), body:L("body.polish")),
        Prompt(id:"grammar", name:L("prompt.grammar"), body:L("body.grammar")),
        Prompt(id:"word", name:L("prompt.word"), body:L("body.word")),
        Prompt(id:"code", name:L("scene.tech"), body:L("body.code")),
        Prompt(id:"mail", name:L("scene.mail"), body:L("body.mail"))
    ] }
    var plain: Bool {
        Interface.tables.values.contains { $0["body.translate"]?.identical(body) == true }
    }
    func expand(_ text: String, _ direction: Direction) throws -> String {
        let values = [text,Direction.name(direction.source),Direction.name(direction.target)]
        var rest = body[...], result = "", found = false
        while let i = rest.firstIndex(where: { $0 == "{" || $0 == "}" }) {
            result += rest[..<i]
            let p = body.distance(from: body.startIndex, to: i) + 1
            guard let k = Self.variables.firstIndex(where: { rest[i...].hasPrefix($0) }) else {
                throw Problem(L("prompt.invalid", String(p)))
            }
            result += values[k]
            found = found || k == 0
            rest = rest[i...].dropFirst(Self.variables[k].count)
        }
        guard found else { throw Problem(L("prompt.missing", String(body.count + 1))) }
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
    static var apple: Self { Model(id:"apple", name:L("apple")) }
    static var deepSeek: Self { Model(name:"DeepSeek", base:"https://api.deepseek.com", model:"deepseek-flash") }
    var local: Bool { id == "apple" }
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
        if local { return L("apple.destination") }
        guard let endpoint else { return L("url.invalid") }
        return "\(Self.loopback(endpoint.host?.lowercased() ?? "") ? L("local") : L("remote")) · \(endpoint.absoluteString) · \(model)"
    }
    func validate() throws {
        if local { return }
        guard endpoint != nil else { throw Problem(L("url.valid")) }
        guard !name.clean.isEmpty, !model.clean.isEmpty else { throw Problem(L("model.missing")) }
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
    static var presets: [SceneConfig] { [
        SceneConfig(id:"daily", name:L("scene.daily"), follow:true),
        SceneConfig(id:"tech", name:L("scene.tech"), prompt:"code"),
        SceneConfig(id:"business", name:L("scene.mail"), prompt:"mail")
    ] }
    var builtin: Bool { Self.presets.contains { $0.id == id } }
}

enum Action: String, CaseIterable, Codable, Identifiable {
    // Keep the v0.1.0 storage keys independent of the displayed language.
    case read = "划词翻译", capture = "截图翻译", input = "输入翻译", extract = "提取文字", replace = "选区替换"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .read: return L("action.read")
        case .capture: return L("action.capture")
        case .input: return L("action.input")
        case .extract: return L("action.extract")
        case .replace: return L("action.replace")
        }
    }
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
        enabled ? (control ? "⌃" : "") + (option ? "⌥" : "") + (shift ? "⇧" : "") + (command ? "⌘" : "") + letter : L("disabled")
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

    // Missing fields in v0.1.0 decode as nil without resetting any settings.
    var languagePair: LanguagePair?
    var languages: LanguagePair {
        guard let pair = languagePair, pair.primary != pair.secondary,
              Direction.languages.contains(pair.primary), Direction.languages.contains(pair.secondary)
        else { return .standard }
        return pair
    }
    mutating func localizePresets() {
        for i in models.indices where models[i].local { models[i].name = L("apple") }
        for preset in SceneConfig.presets {
            if let i = scenes.firstIndex(where:{ $0.id == preset.id }) { scenes[i].name = preset.name }
        }
        // Edited and duplicated templates have their own UUID. Never rewrite those.
        for preset in Prompt.defaults {
            if let i = prompts.firstIndex(where:{ $0.id == preset.id }),
               Interface.tables.values.contains(where:{ $0["body." + preset.id] == prompts[i].body }) {
                prompts[i] = preset
            }
        }
    }

    func affected(_ id: String) -> [String] {
        (global == id ? [L("global")] : []) + scenes.filter { $0.follow ? global == id : $0.ids.contains(id) }.map(\.name)
    }
    func resolve(_ scene: SceneConfig, override: [String]? = nil, prompt: Prompt? = nil) throws -> ([Model],Prompt) {
        let ids = override ?? (scene.follow ? [global] : scene.ids)
        guard !ids.isEmpty, Set(ids).count == ids.count else { throw Problem(L("scene.models")) }
        guard let template = prompt ?? prompts.first(where: { $0.id == scene.prompt }) else { throw Problem(L("scene.invalid")) }
        _ = try template.expand(sample, Direction(sample,source:"en"))
        let list = try ids.map { id in
            guard let m = models.first(where: { $0.id == id && $0.enabled }) else { throw Problem(L("model.disabled")) }
            try m.validate()
            if m.local && !template.plain { throw Problem(L("apple.custom")) }
            return m
        }
        return (list,template)
    }
}
