import Foundation
import Security
import CryptoKit

enum Vault {
    private static func query(_ account: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"com.github.jasondu.yique",
         kSecAttrAccount as String:account, kSecAttrSynchronizable as String:false]
    }
    static func read(_ account: String?) throws -> String {
        guard let account else { return "" }
        var attributes = query(account)
        attributes[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(attributes as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let value = String(data:data, encoding:.utf8)
        else { throw Problem("无法读取钥匙串，请在模型设置中重新填写密钥") }
        return value
    }
    static func add(_ value: String, _ account: String) throws {
        var attributes = query(account)
        attributes[kSecValueData as String] = Data(value.utf8)
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(attributes as CFDictionary,nil) == errSecSuccess else { throw Problem("钥匙串保存失败") }
    }
    static func delete(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound { throw Problem("无法清理旧密钥，请检查钥匙串") }
    }
}

@MainActor final class Store: ObservableObject {
    @Published private(set) var value: Preferences
    @Published var warning = ""
    private let defaults: UserDefaults
    var changed: (() -> Void)?
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey:"settings") {
            do { value = try JSONDecoder().decode(Preferences.self,from:data) }
            catch {
                var invalid = Preferences()
                invalid.global = ""
                value = invalid
                warning = "设置无法读取。请重新选择默认模型。"
            }
        } else { value = Preferences() }
    }
    func update(_ modify: (inout Preferences) -> Void) {
        var next = value
        modify(&next)
        guard let data = try? JSONEncoder().encode(next) else { warning = "无法保存设置"; return }
        defaults.set(data,forKey:"settings")
        value = next
        changed?()
    }
    func saveScene(_ draft: SceneConfig, template: Prompt, copy: Bool) throws -> (SceneConfig,Prompt) {
        var scene = draft
        var prompt = template
        guard !scene.name.clean.isEmpty, !prompt.name.clean.isEmpty else { throw Problem("请填写场景和模板名称") }
        if copy || !value.prompts.contains(prompt) { prompt.id = UUID().uuidString }
        if copy { prompt.name += " 副本" }
        scene.prompt = prompt.id
        if scene.follow { scene.ids = [] }
        // Validate the final binding, including the new identity of a copied prompt.
        _ = try value.resolve(scene,prompt:prompt)
        update {
            if !$0.prompts.contains(prompt) { $0.prompts.append(prompt) }
            if let index = $0.scenes.firstIndex(where:{ $0.id == scene.id }) { $0.scenes[index] = scene }
            else { $0.scenes.append(scene) }
        }
        return (scene,prompt)
    }
    func save(_ draft: Model, key: String, clear: Bool = false, delete: Bool = false) throws {
        let previous = value.models.first { $0.id == draft.id }
        guard !draft.local else { throw Problem("内置模型不可修改") }
        if !delete { try draft.validate() }
        let model = draft.updated(from:previous,newKey:delete ? "" : key.clean,removeKey:clear || delete)
        if let account = model.credential, account != previous?.credential { try Vault.add(key.clean,account) }
        do {
            if let old = previous?.credential, old != model.credential { try Vault.delete(old) }
        } catch {
            if let account = model.credential { try? Vault.delete(account) }
            throw error
        }
        update {
            if let index = $0.models.firstIndex(where: { $0.id == model.id }) {
                if delete { $0.models.remove(at:index) } else { $0.models[index] = model }
            } else if !delete { $0.models.append(model) }
        }
    }
}

struct Job: Equatable {
    let model: Model
    let text: String
    let direction: Direction
    let prompt: Prompt
    static func consent(_ models: [Model]) -> String? {
        guard models.contains(where: { !$0.local }) else { return nil }
        let members = models.map { [$0.id,$0.endpoint?.absoluteString ?? "",$0.model] }.sorted { $0[0] < $1[0] }
        guard let data = try? JSONEncoder().encode(members) else { return nil }
        return Data(SHA256.hash(data:data)).base64EncodedString()
    }
    static func == (lhs: Job, rhs: Job) -> Bool {
        lhs.model == rhs.model && lhs.direction == rhs.direction && lhs.prompt == rhs.prompt &&
        lhs.prompt.body.identical(rhs.prompt.body) && lhs.text.identical(rhs.text)
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Client {
    static func request(_ job: Job, key: String) throws -> URLRequest {
        try job.model.validate()
        guard let url = job.model.endpoint else { throw Problem("请检查服务地址") }
        var request = URLRequest(url:url,timeoutInterval:40)
        request.httpMethod = "POST"
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !key.isEmpty {
            guard key.rangeOfCharacter(from:.newlines) == nil else { throw Problem("密钥包含换行，请重新填写") }
            request.setValue("Bearer \(key)",forHTTPHeaderField:"Authorization")
        }
        let content = try job.prompt.expand(job.text,job.direction)
        request.httpBody = try JSONSerialization.data(withJSONObject:[
            "model":job.model.model, "stream":job.model.stream,
            "messages":[["role":"user","content":content]]
        ])
        return request
    }
    static func check(_ status: Int) throws {
        switch status {
        case 200...299: return
        case 401,403: throw Problem("鉴权失败，请在模型设置中更新密钥或权限")
        case 400,404,422: throw Problem("请核对模型 ID、服务地址和 Chat Completions 支持")
        case 429: throw Problem("请求限流，请稍后重试或检查额度")
        case 300...399: throw Problem("已拒绝重定向，请核实服务地址")
        default: throw Problem("服务返回 HTTP \(status)，请稍后重试")
        }
    }
    struct Response: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { var content: String? }
            var delta: Message?
            var message: Message?
            var finish_reason: String?
        }
        var choices: [Choice]
    }
    static func parse(_ data: Data, stream: Bool) throws -> String {
        guard let response = try? JSONDecoder().decode(Response.self,from:data) else {
            throw Problem("响应格式错误，请检查模型协议")
        }
        guard let choice = response.choices.first else {
            if stream { return "" }
            throw Problem("模型没有返回译文，请重试")
        }
        if let reason = choice.finish_reason, reason != "stop" { throw Problem("输出不完整，请缩短原文或更换模型") }
        return choice.message?.content ?? choice.delta?.content ?? ""
    }
    static func translate(_ job: Job, key: String, timeout: TimeInterval = 40, progress: @escaping @MainActor (String) -> Void) async throws -> String {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request = try request(job,key:key)
        request.timeoutInterval = timeout
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(for:request)
            try check((response as? HTTPURLResponse)?.statusCode ?? 0)
            var result = "", json = "", streaming = response.mimeType == "text/event-stream", done = false
            for try await line in bytes.lines {
                try Task.checkCancellation()
                if line.hasPrefix("data:") {
                    streaming = true
                    let frame = String(line.dropFirst(5)).clean
                    if frame == "[DONE]" { done = true; break }
                    if frame.isEmpty { continue }
                    result += try parse(Data(frame.utf8),stream:true)
                    await progress(result)
                } else if !streaming && !line.hasPrefix(":") && !line.hasPrefix("event:") {
                    json += line
                }
            }
            try Task.checkCancellation()
            if streaming && !done { throw Problem("流式输出中断，请重试。本次内容不能替换选区。") }
            if !streaming { result = try parse(Data(json.utf8),stream:false) }
            guard !result.clean.isEmpty else { throw Problem("没有收到译文，请重试") }
            return result
        } catch let error as URLError {
            if error.code == .timedOut { throw Problem("请求超时，请重试") }
            throw Problem("连接失败或中断，请检查网络和服务地址后重试")
        }
    }
}
