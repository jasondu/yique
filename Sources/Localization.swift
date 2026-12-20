import Foundation

enum Interface {
    static let choices = ["en","zh-Hans","zh-Hant","ja","ko"]
    static let names = ["en":"English","zh-Hans":"简体中文","zh-Hant":"繁體中文","ja":"日本語","ko":"한국어"]
    static func resolve(_ override: String, system: [String] = Locale.preferredLanguages) -> String {
        if choices.contains(override) { return override }
        return system.compactMap(LanguagePair.code).first(where:choices.contains) ?? "en"
    }

    // Background model requests can also format localized errors.
    private static let lock = NSLock()
    #if TESTING
    private static var current = "zh-Hans"
    #else
    private static var current = resolve(UserDefaults.standard.string(forKey:"interfaceLanguage") ?? "")
    #endif
    static var language: String {
        get { lock.withLock { current } }
        set { lock.withLock { current = resolve(newValue) } }
    }
    static let tables: [String:[String:String]] = {
        #if TESTING
        let base = URL(fileURLWithPath:"Resources",isDirectory:true)
        #else
        let base = Bundle.main.resourceURL!
        #endif
        return Dictionary(uniqueKeysWithValues:choices.map { id in
            let url = base.appendingPathComponent("\(id).lproj/Localizable.strings")
            guard let data = try? Data(contentsOf:url),
                  let table = try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:String]
            else { preconditionFailure("Missing localization: \(id)") }
            return (id,table)
        })
    }()
}

func L(_ key: String, _ args: String...) -> String {
    let format = Interface.tables[Interface.language]?[key] ?? Interface.tables["en"]?[key] ?? key
    return args.isEmpty ? format : String(format:format,arguments:args)
}

struct LanguagePair: Codable, Equatable {
    let primary: String
    let secondary: String

    static func code(_ tag: String) -> String? {
        let parts = tag.lowercased().split(whereSeparator:{ $0 == "-" || $0 == "_" })
        guard let first = parts.first else { return nil }
        if first == "zh" {
            if parts.contains("hans") { return "zh-Hans" }
            return parts.contains(where:["hant","hk","tw","mo"].contains) ? "zh-Hant" : "zh-Hans"
        }
        return Direction.languages.first { $0 == first }
    }

    static func system(_ tags: [String]) -> Self {
        let supported = tags.compactMap(code)
        let primary = supported.first ?? "en"
        let secondary = supported.dropFirst().first { $0 != primary && !($0.hasPrefix("zh") && primary.hasPrefix("zh")) }
        return Self(primary:primary,secondary:secondary ?? (primary == "en" ? "es" : "en"))
    }
    #if TESTING
    static let standard = system(["zh-Hans","en"])
    #else
    static let standard = system(Locale.preferredLanguages)
    #endif

    func target(for source: String) -> String {
        // Treat Chinese scripts alike unless the user explicitly chose both.
        let chinese = source.hasPrefix("zh") && primary.hasPrefix("zh") && !secondary.hasPrefix("zh")
        return source == primary || chinese ? secondary : primary
    }

    func changing(primary new: String) -> Self {
        Self(primary:new,secondary:new == secondary ? primary : secondary)
    }
}
