import Foundation

extension Regression {
    @MainActor static func localizationChecks() throws {
        let suite = "test.yique.languages." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite); Interface.language = "zh-Hans" }
        check(Interface.resolve("",system:["fr","ko-KR"]) == "ko","first supported interface")
        check(Interface.resolve("",system:["it-IT"]) == "en","English UI fallback")
        check(Interface.resolve("ja",system:["ko"]) == "ja","manual UI overrides system")
        check(Interface.resolve("",system:["zh-Hant-HK"]) == "zh-Hant" &&
              Interface.resolve("",system:["zh_CN"]) == "zh-Hans","Chinese script selection")
        let jp = LanguagePair.system(["ja-JP","en-US"])
        check(LanguagePair.system(["en-US","en-GB","es-MX"]) == LanguagePair(primary:"en",secondary:"es"),
              "skip duplicate regional variants")
        check(LanguagePair.system(["de-DE"]).primary == "de" && LanguagePair.system([]).secondary == "es",
              "translation languages independent of UI")
        check(LanguagePair.system(["zh-TW","zh-CN"]).secondary == "en","Chinese scripts share fallback")
        check(jp.changing(primary:"en").secondary == "ja","choosing second language swaps pair")
        check(Direction.languages.allSatisfy { primary in
            Direction.languages.filter { $0 != primary }.allSatisfy { secondary in
                let pair = LanguagePair(primary:primary,secondary:secondary)
                return pair.target(for:primary) == secondary && pair.target(for:secondary) == primary &&
                    Direction.languages.allSatisfy { pair.target(for:$0) != $0 }
            }
        },"every selectable pair routes both ways without same-language output")
        check(LanguagePair.system(["zh-HK","ja"]).target(for:"zh-Hans") == "ja" &&
              LanguagePair(primary:"zh-Hans",secondary:"zh-Hant").target(for:"zh-Hant") == "zh-Hans",
              "respect explicitly selected Chinese scripts")
        check(Direction("Bonjour",source:"ja",pair:jp).target == "en" &&
              Direction("Bonjour",target:"ko",pair:jp).target == "ko","manual source or target can override auto")
        let samples = [("こんにちは","ja"),("감사합니다","ko"),("bonjour","fr"),("Hola!","es"),
                       ("Danke","de"),("Grazie","it"),("hello","en"),("Olá","pt")]
        for (input,source) in samples {
            let d = Direction(input,pair:jp)
            check(d.source == source && d.target == (source == "ja" ? "en" : "ja"),"detect and route \(source)")
        }
        check(Direction("hello",source:"ja",target:"it",pair:jp).target == "it","manual choices take priority")
        var v1 = Preferences()
        let custom = Prompt(name:"我自己的模板",body:"保持 {{text}}")
        let scene = SceneConfig(name:"私人",ids:["custom"],prompt:custom.id)
        v1.models.append(Model(id:"custom",name:"My model",base:"https://example.com",model:"example",credential:"ref"))
        v1.prompts.append(custom)
        v1.scenes.append(scene)
        v1.shortcuts["划词翻译"] = Shortcut(letter:"Z")
        v1.approved = ["prior"]
        let old = try JSONEncoder().encode(v1)
        check(!String(decoding:old,as:UTF8.self).contains("languagePair"),"legacy settings fixture")
        defaults.set(old,forKey:"settings")
        let store = Store(defaults:defaults)
        check(store.value.languages == .standard && store.value.prompts.contains(custom),
              "legacy settings start with system pair and existing custom templates")
        let copy = try store.saveScene(store.value.scenes[0],template:Prompt.defaults[0],copy:true)
        store.update { $0.languagePair = jp }
        let keys = Set(Interface.tables["en"]!.keys)
        for id in Interface.choices {
            store.setInterface(id)
            let table = Interface.tables[id]!
            check(Set(table.keys) == keys && table.values.allSatisfy { !$0.clean.isEmpty } &&
                  table.allSatisfy { key,text in
                      text.components(separatedBy:"%@").count == Interface.tables["en"]![key]!.components(separatedBy:"%@").count
                  },"\(id) catalog and placeholders")
            let restored = Store(defaults:defaults)
            let config = restored.value
            check(restored.interfaceLanguage == id && config.languages == jp && Action.read.title == table["action.read"] &&
                  config.scenes[0].name == table["scene.daily"] && config.models[0].name == table["apple"],
                  "\(id) localized presets and saved language")
            check(config.prompts.contains(custom) && config.scenes.contains(scene) && config.models.last?.credential == "ref"
                  && config.approved == ["prior"] && config.shortcuts[Action.read.rawValue]?.letter == "Z",
                  "\(id) preserve v0.1.0 settings")
            check(try config.resolve(copy.0).1 == copy.1,"\(id) copied standard prompt remains usable")
            let direction = Direction(sample,source:"en",pair:jp)
            for prompt in Prompt.defaults {
                let output = try prompt.expand(sample,direction)
                check(output.contains(sample) && !output.contains("{{"),"\(id) \(prompt.id) prompt")
            }
            for mode in [Action.read,.replace,.input,.capture] {
                let session = Session(mode,restored)
                session.text = "Bonjour"
                check(session.direction.target == "ja","\(id) shared language preference for \(mode.letter)")
            }
        }
    }
}
