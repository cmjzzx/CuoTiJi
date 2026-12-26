import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// OpenAI 兼容的 Chat Completions 客户端。DeepSeek 默认地址 https://api.deepseek.com，模型 deepseek-flash（V4.1 Flash，支持图片输入）。
/// 换其他兼容服务（通义、豆包、OpenRouter 等）只需在设置里改地址和模型名。
struct LLMClient {
    struct Config {
        var baseURL: URL
        var model: String
        var apiKey: String
        var timeout: TimeInterval = 180
    }

    enum Part {
        case text(String)
        case jpeg(Data)
    }

    enum ClientError: LocalizedError {
        case missingAPIKey
        case http(Int, String)
        case emptyResponse

        var errorDescription: String? {
            switch self {
            case .missingAPIKey: return "还没有填写 API Key，请到「设置」里填写。"
            case .http(let code, let body):
                if code == 401 { return "API Key 无效（401），请检查设置。" }
                if code == 402 { return "账户余额不足（402）。" }
                if code == 429 { return "请求太频繁（429），请稍后再试。" }
                return "接口返回错误 \(code)：\(body.prefix(300))"
            case .emptyResponse: return "模型返回为空。"
            }
        }
    }

    let config: Config
    var session: URLSession = .shared

    /// 发送一次请求，返回模型的文本内容
    func complete(system: String, user: [Part], temperature: Double = 0, jsonMode: Bool = true) async throws -> String {
        guard !config.apiKey.isEmpty else { throw ClientError.missingAPIKey }

        let userContent: [[String: Any]] = user.map { part in
            switch part {
            case .text(let t):
                return ["type": "text", "text": t]
            case .jpeg(let data):
                return ["type": "image_url",
                        "image_url": ["url": "data:image/jpeg;base64,\(data.base64EncodedString())"]]
            }
        }

        var body: [String: Any] = [
            "model": config.model,
            "temperature": temperature,
            "stream": false,
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": userContent],
            ],
        ]
        if jsonMode { body["response_format"] = ["type": "json_object"] }

        var request = URLRequest(url: config.baseURL.appendingPathComponent("chat/completions"))
        request.httpMethod = "POST"
        request.timeoutInterval = config.timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw ClientError.http(status, String(decoding: data, as: UTF8.self))
        }

        struct Envelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message
            }
            let choices: [Choice]
        }
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let content = envelope.choices.first?.message.content, !content.isEmpty else {
            throw ClientError.emptyResponse
        }
        return content
    }

    /// 请求并解析成指定 JSON 结构；解析失败自动重试一次
    func completeJSON<T: Decodable>(_ type: T.Type, system: String, user: [Part], temperature: Double = 0) async throws -> T {
        var lastError: Error?
        for _ in 0..<2 {
            do {
                let raw = try await complete(system: system, user: user, temperature: temperature)
                return try JSONExtraction.decode(T.self, from: raw)
            } catch let error as ClientError {
                throw error   // 网络/鉴权错误不重试
            } catch {
                lastError = error
            }
        }
        throw lastError ?? ClientError.emptyResponse
    }
}
