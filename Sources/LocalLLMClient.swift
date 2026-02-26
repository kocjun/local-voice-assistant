import Foundation

/// 로컬 LLM 서버(OpenAI 호환 API)와 통신하는 클라이언트.
struct LocalLLMClient {
    let baseURL: String
    let model: String

    /// 서버 헬스체크. `/v1/models` 엔드포인트에 HEAD 요청을 보내 연결 가능 여부를 확인한다.
    func checkHealth(completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "\(baseURL)/v1/models") else {
            completion(false)
            return
        }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.httpMethod = "HEAD"
        URLSession.shared.dataTask(with: request) { _, response, error in
            guard error == nil,
                  let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                completion(false)
                return
            }
            completion(true)
        }.resume()
    }
}
