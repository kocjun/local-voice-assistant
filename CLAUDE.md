# Claude Development Notes for Super Voice Assistant

## Project Guidelines

- Follow the roadmap and tech choices outlined in README.md

## Background Process Management

- When developing and testing changes, run the app in background using: `swift build && swift run SuperVoiceAssistant` with `run_in_background: true`
- Keep the app running in background while the user tests functionality
- Only kill and restart the background instance when making code changes that require a fresh build
- Allow the user to continue using the running instance between agent sessions
- The user prefers to keep the app running for continuous testing

## Git Commit Guidelines

- Never include Claude attribution or Co-Author information in git commits
- Keep commit messages clean and professional without AI-related references

## Architecture Overview

```
main.swift (AppDelegate)
  ├── ModelStateManager         -- 엔진/모델 선택 상태 (싱글톤, @MainActor)
  ├── AudioTranscriptionManager -- 로컬 녹음 + 전사 (WhisperKit/Parakeet 라우팅)
  ├── GeminiAudioRecordingManager -- Gemini 클라우드 녹음/전사
  ├── GeminiStreamingPlayer     -- TTS 재생
  ├── GeminiAudioCollector      -- TTS 오디오 수집 (WebSocket)
  ├── ScreenRecorder            -- 화면 녹화 (ffmpeg)
  ├── VideoTranscriber          -- 비디오 전사 (Gemini API)
  └── UnifiedManagerWindow      -- 통합 설정/관리 UI
        ├── SettingsView        -- 모델 선택/다운로드
        ├── TranscriptionHistoryViewController
        ├── StatsViewController
        └── AudioDevicesViewController
```

SharedModels 라이브러리(`SharedSources/`)는 메인 앱과 모든 테스트/도구 타겟에서 공유됩니다.

## External Dependencies

| 패키지 | 버전 | 용도 |
|--------|------|------|
| `KeyboardShortcuts` (sindresorhus) | exact 1.8.0 | 글로벌 키보드 단축키 |
| `WhisperKit` (argmaxinc) | >= 0.13.0 | 오프라인 음성 전사 (CoreML) |
| `FluidAudio` (FluidInference) | >= 0.7.9 | Parakeet 오프라인 전사 엔진 |

## Keyboard Shortcuts

| 단축키 | 기능 |
|--------|------|
| **Cmd+Opt+Z** | 로컬 오프라인 전사 (WhisperKit 또는 Parakeet) |
| **Cmd+Opt+X** | Gemini 클라우드 전사 |
| **Cmd+Opt+S** | 선택 텍스트 TTS 읽어주기 (재생 중 재입력 시 취소) |
| **Cmd+Opt+C** | 화면 녹화 시작/중지 + 자동 전사 |
| **Cmd+Opt+A** | 전사 기록 창 열기 |
| **Cmd+Opt+V** | 마지막 전사 텍스트 커서 위치에 붙여넣기 |
| **Escape** | 녹음 취소 |

## Completed Features

### Offline Transcription - WhisperKit

**Status**: ✅ Complete
**Key Files**:
- `Sources/AudioTranscriptionManager.swift` - 로컬 녹음 + WhisperKit/Parakeet 라우팅
- `Sources/WhisperModelDownloader.swift` - 모델 다운로드 로직
- `SharedSources/WhisperModelManager.swift` - 모델 다운로드 상태 추적 및 메타데이터 관리
- `Sources/ModelStateManager.swift` - 전사 엔진/모델 선택 상태 관리

**Features**:
- ✅ Cmd+Opt+Z 단축키로 오프라인 전사
- ✅ 다양한 모델 크기 선택 (tiny ~ large)
- ✅ CoreML 기반 온디바이스 추론

### Offline Transcription - Parakeet (FluidAudio)

**Status**: ✅ Complete and integrated into main app
**Key Files**:
- `SharedSources/ParakeetTranscriber.swift` - FluidAudio Parakeet 래퍼 (v2/v3 모델)
- `Sources/ModelStateManager.swift` - Parakeet 엔진 지원 포함
- `Sources/SettingsWindow.swift` - Parakeet 설정 UI
- `Sources/ModelCardViews.swift` - Parakeet 모델 카드 UI

**Features**:
- ✅ FluidAudio Parakeet v2/v3 모델 지원
- ✅ WhisperKit과 런타임 전환 가능
- ✅ 짧은 녹음 시 무음 패딩 자동 추가
- ✅ 모델 언로드 시 Downloaded 상태 보존
- ✅ 불완전 다운로드 자동 재시작
- ✅ 동시 다운로드 방지

### Gemini Live TTS Integration

**Status**: ✅ Complete and integrated into main app
**Key Files**:
- `SharedSources/GeminiStreamingPlayer.swift` - Streaming TTS playback engine
- `SharedSources/GeminiAudioCollector.swift` - Audio collection and WebSocket handling
- `SharedSources/SmartSentenceSplitter.swift` - Text processing for optimal speech

**Features**:
- ✅ Cmd+Opt+S 단축키로 선택 텍스트 읽어주기
- ✅ WebSocket 스트리밍으로 낮은 레이턴시 실현
- ✅ Smart sentence splitting으로 자연스러운 발화
- ✅ TimePitch 효과로 15% 속도 향상

### Gemini Audio Transcription

**Status**: ✅ Complete and integrated into main app
**Key Files**:
- `SharedSources/GeminiAudioTranscriber.swift` - Gemini API audio transcription
- `Sources/GeminiAudioRecordingManager.swift` - Audio recording manager for Gemini

**Features**:
- ✅ Cmd+Opt+X 단축키로 Gemini 클라우드 전사
- ✅ Gemini 2.5 Flash API 사용
- ✅ WAV 오디오 변환 및 base64 인코딩
- ✅ 침묵 감지 및 자동 필터링
- ✅ WhisperKit/Parakeet 녹음 및 화면 녹화와 상호 배제

### Screen Recording & Video Transcription

**Status**: ✅ Complete
**Key Files**:
- `Sources/ScreenRecorder.swift` - ffmpeg 기반 화면 녹화
- `SharedSources/VideoTranscriber.swift` - Gemini 2.5 Flash API로 비디오 전사

**Features**:
- ✅ Cmd+Opt+C 단축키로 화면 녹화 시작/중지
- ✅ 녹화 완료 후 자동 전사

### Transcription History & Stats

**Status**: ✅ Complete
**Key Files**:
- `Sources/TranscriptionHistory.swift` - 전사 기록 저장/로드 (JSON)
- `Sources/TranscriptionHistoryViewController.swift` - 전사 기록 UI
- `Sources/TranscriptionStats.swift` - 통계 추적
- `Sources/StatsViewController.swift` - 통계 UI

### Audio Device Management

**Status**: ✅ Complete
**Key Files**:
- `SharedSources/AudioDeviceManager.swift` - 오디오 입출력 장치 관리
- `Sources/AudioDevicesViewController.swift` - 오디오 장치 설정 UI

### Text Replacements

**Status**: ✅ Complete
**Key Files**:
- `Sources/TextReplacements.swift` - config.json 기반 텍스트 자동 치환
- `config.json` - 치환 규칙 정의 (예: "Cloud Code" → "Claude Code")
