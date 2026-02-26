import Foundation

/// 앱 전역 설정. 환경변수(.env 및 프로세스 환경)에서 읽는다.
struct AppConfig {

    // MARK: - Gemini

    /// Gemini API 키 (없으면 nil)
    static var geminiAPIKey: String? {
        ProcessInfo.processInfo.environment["GEMINI_API_KEY"]?.nilIfEmpty
    }

    /// Gemini 기능 활성화 여부.
    /// USE_GEMINI=false 이거나 GEMINI_API_KEY가 없으면 false.
    static var useGemini: Bool {
        guard let flag = ProcessInfo.processInfo.environment["USE_GEMINI"] else {
            return geminiAPIKey != nil
        }
        return flag.lowercased() == "true"
    }

    // MARK: - Local LLM

    static var localLLMHost: String {
        ProcessInfo.processInfo.environment["LOCAL_LLM_HOST"] ?? "192.168.10.58"
    }

    static var localLLMPort: Int {
        Int(ProcessInfo.processInfo.environment["LOCAL_LLM_PORT"] ?? "8093") ?? 8093
    }

    static var localLLMModel: String {
        ProcessInfo.processInfo.environment["LOCAL_LLM_MODEL"] ?? "exaone-32b"
    }

    static var localLLMBaseURL: String {
        "http://\(localLLMHost):\(localLLMPort)"
    }

    /// 전사 후처리에 로컬 LLM 사용 여부
    static var useLocalLLMPostprocess: Bool {
        ProcessInfo.processInfo.environment["LOCAL_LLM_POSTPROCESS"]?.lowercased() == "true"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
