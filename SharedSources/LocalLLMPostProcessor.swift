import Foundation

/// 음성 전사 결과를 로컬 LLM으로 후처리하여 오류를 수정한다
public class LocalLLMPostProcessor {

    private let client: LocalLLMClient

    private static let systemPrompt = """
    당신은 음성 인식 텍스트 교정 전문가입니다.
    STT(음성-텍스트) 시스템의 출력을 받아서 다음 작업을 수행하세요:
    1. 맞춤법 오류 수정
    2. 문장 부호 추가
    3. 음성 인식 오류로 보이는 단어 수정 (문맥 기반)
    4. 불필요한 반복 제거
    수정된 텍스트만 출력하고, 설명이나 추가 내용은 넣지 마세요.
    """

    public init(client: LocalLLMClient) {
        self.client = client
    }

    public func refine(
        text: String,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.success(text))
            return
        }

        client.complete(
            systemPrompt: Self.systemPrompt,
            userMessage: text,
            maxTokens: 1024,
            temperature: 0.1,
            completion: completion
        )
    }
}
