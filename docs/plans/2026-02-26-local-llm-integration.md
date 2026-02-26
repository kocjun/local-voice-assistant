# Local LLM Integration Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 로컬 LLM 서버(192.168.10.58:8093, mlx-lm exaone-32b)를 연동하고, Gemini 비활성화 플래그를 추가하여 오프라인 음성인식 기능을 독립적으로 테스트할 수 있도록 한다.

**Architecture:**
- `.env` 파일에 로컬 LLM 서버 정보와 `USE_GEMINI` 플래그를 추가
- `AppConfig.swift`로 환경변수를 중앙 집중 관리
- `LocalLLMClient.swift`(OpenAI 호환 API 클라이언트)로 mlx-lm 서버와 통신
- `USE_GEMINI=false` 시 Gemini 기능(Cmd+Opt+X, Cmd+Opt+S)을 우아하게 비활성화하고 WhisperKit/Parakeet 전사로 대체
- 로컬 LLM은 전사 결과 텍스트의 후처리(오류 수정, 정제)에 활용 가능

**Tech Stack:** Swift, mlx-lm OpenAI-compatible REST API (`/v1/chat/completions`), AVFoundation, WhisperKit, FluidAudio (Parakeet)

---

## Task 1: .env 파일 생성 및 환경변수 추가

**Files:**
- Create: `.env` (gitignore 대상)
- Modify: `.gitignore` (이미 있으면) 또는 신규 생성

**Step 1: .env 파일 생성**

```bash
cat > /Users/yeongchang.jeon/workspace/local-voice-assistant/.env << 'EOF'
# Gemini API (클라우드 기능용)
GEMINI_API_KEY=your_gemini_api_key_here

# Gemini 기능 활성화 여부 (false로 설정하면 로컬 전용 모드)
USE_GEMINI=false

# 로컬 LLM 서버 설정 (mlx-lm)
LOCAL_LLM_HOST=192.168.10.58
LOCAL_LLM_PORT=8093
LOCAL_LLM_MODEL=exaone-32b

# 로컬 LLM으로 전사 결과 후처리 여부
LOCAL_LLM_POSTPROCESS=true
EOF
```

**Step 2: .gitignore에 .env 추가 (없으면 생성)**

```bash
echo ".env" >> .gitignore
```

**Step 3: 빌드 확인 (변경 없으므로 바로 통과)**

```bash
swift build 2>&1 | tail -5
```
Expected: `Build complete!`

**Step 4: Commit**

```bash
git add .gitignore
git commit -m "chore: add .env to gitignore"
```

---

## Task 2: AppConfig.swift 생성 (중앙 환경변수 관리)

**Files:**
- Create: `Sources/AppConfig.swift`

**Step 1: AppConfig.swift 작성**

```swift
// Sources/AppConfig.swift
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
            // 환경변수 없으면 API 키 유무로 판단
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
```

**Step 2: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 3: Commit**

```bash
git add Sources/AppConfig.swift
git commit -m "feat: add AppConfig for centralized environment variable management"
```

---

## Task 3: LocalLLMClient.swift 생성 (OpenAI 호환 클라이언트)

mlx-lm은 `/v1/chat/completions` OpenAI 호환 엔드포인트를 제공한다.

**Files:**
- Create: `SharedSources/LocalLLMClient.swift`
- Modify: `Package.swift` (SharedModels 타겟에 파일 자동 포함되므로 수정 불필요)

**Step 1: LocalLLMClient.swift 작성**

```swift
// SharedSources/LocalLLMClient.swift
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

    // MARK: - Chat Completion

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

            // Parse OpenAI-compatible response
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
```

**Step 2: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 3: Commit**

```bash
git add SharedSources/LocalLLMClient.swift
git commit -m "feat: add LocalLLMClient for OpenAI-compatible mlx-lm server"
```

---

## Task 4: main.swift에서 USE_GEMINI 플래그 적용

Gemini 초기화 블록을 `AppConfig.useGemini`로 감싸서, `USE_GEMINI=false`일 때 Gemini 컴포넌트를 초기화하지 않는다.

**Files:**
- Modify: `Sources/main.swift` (약 65-80줄, applicationDidFinishLaunching)

**Step 1: Gemini 초기화 블록 수정**

현재 코드 (`Sources/main.swift:70-80`):
```swift
if let apiKey = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !apiKey.isEmpty {
    if #available(macOS 14.0, *) {
        streamingPlayer = GeminiStreamingPlayer(playbackSpeed: 1.15)
        audioCollector = GeminiAudioCollector(apiKey: apiKey)
        print("✅ Streaming TTS components initialized")
    } else {
        print("⚠️ Streaming TTS requires macOS 14.0 or later")
    }
} else {
    print("⚠️ GEMINI_API_KEY not found in environment variables")
}
```

변경 후:
```swift
if AppConfig.useGemini, let apiKey = AppConfig.geminiAPIKey {
    if #available(macOS 14.0, *) {
        streamingPlayer = GeminiStreamingPlayer(playbackSpeed: 1.15)
        audioCollector = GeminiAudioCollector(apiKey: apiKey)
        print("✅ Streaming TTS components initialized")
    } else {
        print("⚠️ Streaming TTS requires macOS 14.0 or later")
    }
} else if !AppConfig.useGemini {
    print("ℹ️ Gemini disabled (USE_GEMINI=false) — local-only mode")
} else {
    print("⚠️ GEMINI_API_KEY not found — Gemini features unavailable")
}
```

**Step 2: LocalLLMClient 싱글톤 추가 (AppDelegate 속성)**

`AppDelegate` 클래스 속성 목록에 추가:
```swift
private var localLLMClient: LocalLLMClient = LocalLLMClient(
    baseURL: AppConfig.localLLMBaseURL,
    model: AppConfig.localLLMModel
)
```

**Step 3: 앱 시작 로그에 설정 출력 추가**

`applicationDidFinishLaunching` 초반부:
```swift
print("🖥️ Local LLM: \(AppConfig.localLLMBaseURL) / model: \(AppConfig.localLLMModel)")
print("☁️ Gemini enabled: \(AppConfig.useGemini)")
```

**Step 4: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 5: Commit**

```bash
git add Sources/main.swift
git commit -m "feat: apply USE_GEMINI flag and initialize LocalLLMClient in AppDelegate"
```

---

## Task 5: Cmd+Opt+X 핸들러 - Gemini 비활성화 시 처리

`USE_GEMINI=false`일 때 Cmd+Opt+X(Gemini 오디오 녹음)를 누르면 안내 메시지를 보여주거나 WhisperKit/Parakeet 전사로 리다이렉트한다.

**Files:**
- Modify: `Sources/main.swift` (geminiAudioRecording 단축키 핸들러)

**Step 1: 핸들러 수정**

`KeyboardShortcuts.onKeyUp(for: .geminiAudioRecording)` 블록 맨 앞에 추가:
```swift
// Gemini 비활성화 시 오프라인 전사로 리다이렉트
guard AppConfig.useGemini else {
    let notification = NSUserNotification()
    notification.title = "Gemini 비활성화됨"
    notification.informativeText = "Cmd+Opt+Z로 오프라인 전사(WhisperKit/Parakeet)를 사용하세요"
    NSUserNotificationCenter.default.deliver(notification)
    print("ℹ️ Gemini disabled — redirecting to offline transcription (Cmd+Opt+Z)")
    return
}
```

**Step 2: Cmd+Opt+S (TTS) 핸들러에도 동일 처리**

`handleReadSelectedTextToggle()` 메서드 시작 부분에 추가:
```swift
guard AppConfig.useGemini else {
    let notification = NSUserNotification()
    notification.title = "TTS 비활성화됨"
    notification.informativeText = "Gemini가 비활성화되어 TTS를 사용할 수 없습니다"
    NSUserNotificationCenter.default.deliver(notification)
    return
}
```

**Step 3: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 4: Commit**

```bash
git add Sources/main.swift
git commit -m "feat: gracefully disable Gemini features when USE_GEMINI=false"
```

---

## Task 6: LocalLLM 헬스체크 및 연결 상태 로그

앱 시작 시 로컬 LLM 서버가 응답하는지 확인하고 로그를 남긴다.

**Files:**
- Modify: `Sources/main.swift` (applicationDidFinishLaunching 후반부)

**Step 1: 헬스체크 코드 추가**

```swift
// 로컬 LLM 서버 연결 확인 (백그라운드)
localLLMClient.checkHealth { isAvailable in
    DispatchQueue.main.async {
        if isAvailable {
            print("✅ Local LLM server reachable: \(AppConfig.localLLMBaseURL)")
        } else {
            print("⚠️ Local LLM server NOT reachable: \(AppConfig.localLLMBaseURL)")
        }
    }
}
```

**Step 2: 빌드 및 실행 테스트**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

```bash
# 실행하여 로그 확인 (백그라운드)
swift run SuperVoiceAssistant
# 로그에서 확인할 것:
# 🖥️ Local LLM: http://192.168.10.58:8093 / model: exaone-32b
# ☁️ Gemini enabled: false
# ✅ Local LLM server reachable: http://192.168.10.58:8093
```

**Step 3: Commit**

```bash
git add Sources/main.swift
git commit -m "feat: add local LLM health check on app startup"
```

---

## Task 7: 전사 결과 후처리 - LocalLLMPostProcessor

선택적 기능: WhisperKit/Parakeet 전사 결과를 로컬 LLM으로 후처리하여 정확도 향상.
`LOCAL_LLM_POSTPROCESS=true`일 때만 동작.

**Files:**
- Create: `SharedSources/LocalLLMPostProcessor.swift`

**Step 1: LocalLLMPostProcessor.swift 작성**

```swift
// SharedSources/LocalLLMPostProcessor.swift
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
```

**Step 2: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 3: Commit**

```bash
git add SharedSources/LocalLLMPostProcessor.swift
git commit -m "feat: add LocalLLMPostProcessor for transcription refinement"
```

---

## Task 8: AudioTranscriptionManager에 후처리 연동

`LOCAL_LLM_POSTPROCESS=true`일 때 WhisperKit/Parakeet 전사 완료 후 자동으로 후처리.

**Files:**
- Modify: `Sources/AudioTranscriptionManager.swift`

**Step 1: AudioTranscriptionManager에 postProcessor 추가**

```swift
// AudioTranscriptionManager.swift 속성 추가
private var postProcessor: LocalLLMPostProcessor?

// init() 또는 setup에서 초기화
if AppConfig.useLocalLLMPostprocess {
    let client = LocalLLMClient(
        baseURL: AppConfig.localLLMBaseURL,
        model: AppConfig.localLLMModel
    )
    postProcessor = LocalLLMPostProcessor(client: client)
    print("✅ LocalLLM post-processor enabled")
}
```

**Step 2: 전사 완료 콜백에서 후처리 호출**

전사 완료 후 delegate에 결과를 전달하기 전에:
```swift
// 후처리가 활성화된 경우 LLM으로 정제
if let processor = self.postProcessor {
    processor.refine(text: transcribedText) { result in
        let finalText = (try? result.get()) ?? transcribedText
        DispatchQueue.main.async {
            self.delegate?.transcriptionCompleted(finalText)
        }
    }
} else {
    DispatchQueue.main.async {
        self.delegate?.transcriptionCompleted(transcribedText)
    }
}
```

> ⚠️ 주의: `AudioTranscriptionManager.swift`의 실제 delegate 호출 패턴을 먼저 읽고 (`Read Sources/AudioTranscriptionManager.swift`) 정확한 위치에 삽입할 것.

**Step 3: 빌드 확인**

```bash
swift build 2>&1 | grep -E "(error:|Build complete)"
```
Expected: `Build complete!`

**Step 4: Commit**

```bash
git add Sources/AudioTranscriptionManager.swift
git commit -m "feat: integrate LocalLLM post-processing into AudioTranscriptionManager"
```

---

## Task 9: 통합 테스트

**Step 1: 앱 빌드 후 백그라운드 실행**

```bash
swift build && swift run SuperVoiceAssistant &
```

**Step 2: 로컬 LLM 서버 연결 확인**

터미널에서:
```bash
curl -s http://192.168.10.58:8093/v1/models | python3 -m json.tool
```
Expected: 모델 목록 JSON (exaone-32b 포함)

**Step 3: 직접 API 호출 테스트**

```bash
curl -s http://192.168.10.58:8093/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
    "model": "exaone-32b",
    "messages": [
      {"role": "system", "content": "당신은 텍스트 교정 전문가입니다."},
      {"role": "user", "content": "안녕하세요 제 이름은 김철수입니다."}
    ],
    "max_tokens": 100
  }' | python3 -m json.tool
```
Expected: `choices[0].message.content`에 응답 텍스트

**Step 4: 오프라인 전사 테스트 (Cmd+Opt+Z)**

1. 앱 메뉴바에서 실행 중인지 확인
2. `Cmd+Opt+Z` 누르고 한국어로 말하기 (예: "안녕하세요 테스트입니다")
3. 전사 결과가 클립보드에 복사되는지 확인
4. `LOCAL_LLM_POSTPROCESS=true`면 후처리된 텍스트 확인

**Step 5: Gemini 비활성화 확인 (Cmd+Opt+X)**

1. `Cmd+Opt+X` 누르기
2. "Gemini 비활성화됨" 알림이 나타나는지 확인

**Step 6: 설정 기록**

`.env` 파일 최종 내용 확인:
```bash
cat .env
```
Expected:
```
GEMINI_API_KEY=your_gemini_api_key_here
USE_GEMINI=false
LOCAL_LLM_HOST=192.168.10.58
LOCAL_LLM_PORT=8093
LOCAL_LLM_MODEL=exaone-32b
LOCAL_LLM_POSTPROCESS=true
```

---

## 구현 요약

| 신규 파일 | 역할 |
|-----------|------|
| `.env` | 환경 설정 (gitignore) |
| `Sources/AppConfig.swift` | 환경변수 중앙 관리 |
| `SharedSources/LocalLLMClient.swift` | mlx-lm OpenAI 호환 클라이언트 |
| `SharedSources/LocalLLMPostProcessor.swift` | 전사 후처리 |

| 수정 파일 | 변경 내용 |
|-----------|-----------|
| `Sources/main.swift` | USE_GEMINI 플래그 적용, 헬스체크, Gemini 비활성화 처리 |
| `Sources/AudioTranscriptionManager.swift` | 후처리 연동 |

## 음성인식 테스트 흐름 (USE_GEMINI=false)

```
마이크 → Cmd+Opt+Z
→ AudioTranscriptionManager (WhisperKit 또는 Parakeet)
→ [LOCAL_LLM_POSTPROCESS=true] LocalLLMPostProcessor (exaone-32b)
→ 클립보드 복사 + 히스토리 저장
→ Cmd+Opt+V로 붙여넣기
```
