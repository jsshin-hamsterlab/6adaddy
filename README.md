# 6adaddyFnDictation

## 🚨 중요: 현재 저장소의 DMG 파일 위치

> ### ✅ 설치용 DMG는 **여기 1개**입니다
> 상대 경로: `./dist/6adaddyFnDictation-macos-arm64.dmg`

빠르게 폴더 열기:

```bash
open ./dist
```

빠르게 설치 파일 확인:

```bash
ls -lh ./dist/6adaddyFnDictation-macos-arm64.dmg
```

---

> macOS 메뉴바 음성 입력 앱  
> **fn 키를 누르고 말하면 → fn 키를 떼는 순간 커서 위치에 텍스트 입력**

---

## ✨ 핵심 기능

- `fn` 키 **홀드-투-토크** 녹음
- Whisper (`large-v3-turbo`) 기반 로컬 음성 인식
- 활성 입력창(커서 위치)으로 즉시 텍스트 입력
- 기본 한국어 + 영어 단어/문장 혼합 보정
- **DMG만으로 설치 가능** (사용자 Homebrew/CLI 설치 불필요)
- 첫 실행 시 모델 자동 준비(없으면 자동 다운로드)

---

## 🚀 일반 사용자 설치 (권장)

1. GitHub Releases에서 `6adaddyFnDictation-macos-arm64.dmg` 다운로드
2. DMG 열기
3. `6adaddyFnDictation.app`를 `Applications`로 드래그
4. `응용 프로그램` 폴더에서 앱 더블클릭 실행

> 공증(notarization) 전 빌드라면 경고가 뜰 수 있습니다.  
> 이 경우 앱 우클릭 → **열기**로 1회 허용하세요.

### 최초 실행 권한 (macOS 한글 기준)

`시스템 설정 → 개인정보 보호 및 보안`에서 아래 3개를 허용:

- **마이크**
- **손쉬운 사용**
- **입력 모니터링**

---

## 🎙️ 사용 방법

1. 텍스트를 입력할 앱(예: iTerm2, Notion, VSCode)에 커서를 둡니다.
2. `fn` 키를 누른 채 말합니다.
3. `fn` 키를 떼면 음성 인식 후 텍스트가 입력됩니다.

---

## 🤖 모델 동작 방식 (자동)

앱은 시작 시 아래 경로를 확인합니다:

- `~/Library/Application Support/6adaddyFnDictation/models/ggml-large-v3-turbo.bin`

모델이 없으면:
1. 기존 호환 경로에서 재사용 시도
2. 없으면 자동 다운로드

즉, **대부분의 사용자는 모델을 수동으로 받을 필요가 없습니다.**  
(첫 실행 시 네트워크 상태에 따라 1~2분 이상 걸릴 수 있음)

---

## 🛠️ 빠른 문제 해결

### 1) `whisper-cli 종료코드 9`가 뜰 때

구버전 앱 또는 손상된 앱 번들일 가능성이 큽니다.

1. 앱 완전 종료
2. 기존 앱 삭제 후 최신 DMG로 재설치
3. 아래 명령으로 내장 런타임 확인:

```bash
APP_PATH="$(mdfind "kMDItemCFBundleIdentifier == 'so.6adaddy.local'" | head -n 1)"
"$APP_PATH/Contents/MacOS/whisper-cli" -h
```

정상이라면 도움말이 출력되고 종료코드 0입니다.

### 2) 권한을 허용했는데도 비활성으로 보일 때

```bash
./scripts/reset_tcc_permissions.sh
```

실행 후 앱 재실행 + 권한 3종 재허용.

### 3) 모델 파일을 못 찾는다고 나올 때

앱을 재실행해 자동 준비를 다시 시도하세요. 그래도 실패하면:

```bash
./scripts/download_large_v3_turbo.sh
```

### 4) `PCH ... module cache path` / `SwiftShims` 오류

프로젝트 경로 변경 시 캐시 충돌입니다:

```bash
./scripts/clean_rebuild_run.sh
```

필요 시 Xcode 캐시까지 정리:

```bash
./scripts/clean_rebuild_run.sh --with-derived-data
```

### 5) 앱이 응용 프로그램 폴더에 안 보일 때

```bash
APP_PATH="$(mdfind "kMDItemCFBundleIdentifier == 'so.6adaddy.local'" | head -n 1)"
open "$(dirname "$APP_PATH")"
killall Finder
open "$(dirname "$APP_PATH")"
```

### 6) 완전 제거(앱 + 데이터)

```bash
pkill -x "6adaddyFnDictation" 2>/dev/null || true
mdfind "kMDItemCFBundleIdentifier == 'so.6adaddy.local'" | while IFS= read -r APP_PATH; do
  [ -n "$APP_PATH" ] && rm -rf "$APP_PATH"
done
rm -rf "$HOME/Library/Application Support/6adaddyFnDictation"
```

---

## 👩‍💻 개발자 가이드

### 요구사항

- macOS 15+
- Xcode 16+ 또는 Swift 6.2+
- `whisper-cli` (개발/빌드 시)

설치:

```bash
./scripts/setup_whisper_cpp.sh
```

### 개발 실행

```bash
swift run
```

앱 번들 실행(권장):

```bash
./scripts/run_app_bundle.sh --rebuild
```

재빌드 없이 재실행:

```bash
./scripts/run_app_bundle.sh
```

설치 경로 변경:

```bash
SIXADADDY_APP_PATH="/원하는/경로/6adaddyFnDictation.app" ./scripts/run_app_bundle.sh --rebuild
```

---

## 📦 릴리즈

로컬 릴리즈 아티팩트 생성:

```bash
./scripts/release_local.sh
```

생성물:

- `./dist/6adaddyFnDictation.app`
- `./dist/6adaddyFnDictation-macos-arm64.dmg`
- `./dist/SHA256SUMS.txt`

단계별 실행:

```bash
./scripts/build_release_app.sh
./scripts/package_dmg.sh
```

---

## ⚙️ 설정 항목

Settings에서 조정 가능:

- Model path
- 기본 언어 (`ko`)
- 혼합언어 보정 on/off
- 보조 언어 (`auto` 권장)
- 영어 사전 (별칭 매핑)
- 영어 보정 민감도 (0~1)
- 최대 녹음 시간
- 로그 레벨

로그 확인:

```bash
log stream --predicate 'subsystem == "so.6adaddy.local"' --info
```
