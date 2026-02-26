import Foundation

/// mlx-lm 등 OpenAI 호환 로컬 LLM 서버와 통신하는 클라이언트
public class LocalLLMClient {

    private let baseURL: String
    private let model: String
    private let session: URLSession

    public init(baseURL: String, model: String) {
        self.baseURL = baseURL
        self.model = model
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        self.session = URLSession(configuration: config)
    }

    public enum LLMError: Error, LocalizedError {
        case serverUnreachable(String)
        case requestFailed(Int, String)
        case emptyResponse
        case invalidURL

        public var errorDescription: String? {
            switch self {
            case .serverUnreachable(let msg): return "로컬 LLM 서버 접속 실패: \(msg)"
            case .requestFailed(let code, let msg): return "요청 실패 (HTTP \(code)): \(msg)"
            case .emptyResponse: return "빈 응답"
            case .invalidURL: return "잘못된 URL"
            }
        }
    }

    /// 단일 텍스트 완성 요청
    public func complete(
        systemPrompt: String,
        userMessage: String,
        maxTokens: Int = 512,
        temperature: Double = 0.2,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard let url = URL(string: "\(baseURL)/v1/chat/completions") else {
            completion(.failure(LLMError.invalidURL))
            return
        }

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userMessage]
            ],
            "max_tokens": maxTokens,
            "temperature": temperature
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: body) else {
            completion(.failure(LLMError.requestFailed(0, "JSON 직렬화 실패")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = jsonData

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(LLMError.serverUnreachable(error.localizedDescription)))
                return
            }
            guard let data = data else {
                completion(.failure(LLMError.emptyResponse))
                return
            }
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                let msg = String(data: data, encoding: .utf8) ?? "unknown"
                completion(.failure(LLMError.requestFailed(http.statusCode, msg)))
                return
            }

            // OpenAI 호환 응답 파싱
            struct Response: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let content: String }
                    let message: Message
                }
                let choices: [Choice]
            }

            do {
                let response = try JSONDecoder().decode(Response.self, from: data)
                let text = response.choices.first?.message.content ?? ""
                completion(.success(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    /// 서버 연결 상태 확인
    public func checkHealth(completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "\(baseURL)/v1/models") else {
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        session.dataTask(with: request) { _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            completion(ok)
        }.resume()
    }
}
