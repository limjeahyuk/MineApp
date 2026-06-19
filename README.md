# MineApp 💣

SwiftUI로 만든 **iOS(iPhone/iPad) 지뢰찾기(Minesweeper)** 앱. 전체 다크 테마 + **멀티플레이 레이스/친구 대전** 지원.

![platform](https://img.shields.io/badge/platform-iOS%2017%2B-black)
![swift](https://img.shields.io/badge/Swift-5%2F6-orange)

> 📌 **문서 안내**
> - **이 파일(README)** — 기능 / 실행 / 코드 구조 요약 (지금 무엇이 있는지)
> - [`ARCHITECTURE.md`](ARCHITECTURE.md) — 코드 상세 구조 / 파일별 역할 / 데이터 흐름 (개발 시 참고)
> - [`기획노트.md`](기획노트.md) — **앞으로의 기획·아이디어를 여기에 자유롭게 적으세요**
> - [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md) — Firebase 온라인 매칭 셋업 단계
> - [`MULTIPLAYER_REALTIME_PLAN.md`](MULTIPLAYER_REALTIME_PLAN.md) — 멀티 작업 이력/이어서 하기 노트

---

## 🔒 출시 전 필수 — 보안 잠금 (지금은 일부러 열어둠)

> **현재 상태(개발용): Firestore·Realtime Database 둘 다 "테스트 모드 = 누구나 읽기/쓰기" 입니다.**
> 개발·테스트 편의를 위해 일부러 열어둔 것이며, **앱을 실제 출시하기 전에 반드시 아래를 잠가야** 합니다.
> (열어둔 채로 출시하면 누구나 외부에서 DB를 읽고/덮어쓸 수 있음)

**출시 전 체크리스트** — 끝나면 `[ ]` → `[x]`:
- [ ] **Firebase 결제를 Blaze(종량제)로 전환** + **예산 알림(budget alert)** 설정
- [ ] **익명 인증(Anonymous Auth)** 켜기 (잠금 규칙의 전제) — 콘솔 ▸ Authentication ▸ 익명 사용 설정 + `FirebaseAuth` 추가
- [ ] **Realtime Database 규칙 잠그기** (참가자만) — 잠금 규칙은 [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md) "출시용 잠금 규칙" 참고
- [ ] **Firestore 규칙 잠그기** (참가자만) — 위 문서의 잠금 규칙 사용
- [ ] **App Check** 켜기 (외부 남용 방지)
- [ ] **데이터 정리** — 끝난 `matches/<id>`·`boards/<id>` 삭제(나갈 때/Cloud Function/TTL)

> 잠글 때 붙여넣을 **완성된 규칙**은 [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md) 하단에 준비돼 있습니다.
> 비용 요약: 이 게임은 Firebase에서 매우 저렴(트래픽 붙기 전 사실상 무료, RTDB는 쓰기당 과금 없음). 가장 큰 리스크는 비용이 아니라 **규칙을 열어둔 채 출시하는 것**.

---

## 기능

### 싱글 (혼자 하기)
- **난이도 4단계**
  | 난이도 | 크기 | 지뢰 | 화면 |
  |--------|------|------|------|
  | 초급   | 9×9   | 10  | 세로 |
  | 중급   | 16×16 | 40  | 세로 |
  | 고급   | 30×16 | 99  | 세로(세로로 긴 판) |
  | 최고급 | 18×40 | 180 | **가로**(가로로 긴 초대형) |
- **첫 클릭(탭) 안전 보장**: 첫 칸과 주변 8칸엔 절대 지뢰가 놓이지 않음
- **빈 칸 연쇄 오픈**(flood fill): 주변 지뢰 0인 칸을 열면 자동 확장
- **숫자 코드(chord)**: 열린 숫자 칸을 탭하면 주변 깃발 수가 맞을 때 나머지 일괄 오픈
- **깃발**: 길게 누르기로 토글(+햅틱), 남은 지뢰 카운터 연동
- **타이머 / 지뢰 카운터 / 표정 버튼**(🙂😎😵), 승/패 시 햅틱
- **판 코드 / 최고 기록**: 모든 판은 시드로 결정적 생성 → `I-3F8A2C` 같은 코드로 공유 가능, 같은 코드 판의 개인 최고 시간 저장

### 멀티 (함께하기)
- **멀티플레이 레이스** — 자동 대기열 매칭(같은 난이도 아무나). 같은 보드를 누가 더 빨리 깨는지 경쟁
- **봇과 연습** — 오프라인 가짜 상대(Mock)와 레이스
- **친구와 대전(방 코드)** — 방 만들기 → 6자리 코드 발급(복사·공유) → 친구가 코드로 입장 → 같은 보드 실시간 레이스
- **두 가지 승리 규칙** (방 만들 때 선택)
  - **스피드** — 각자 같은 보드(같은 시드)를 받아 **먼저 다 클리어**하면 승 (기본)
  - **지뢰 대결(score)** — **하나의 보드를 둘이 실시간 공유**한다. 내가 칸을 열거나 깃발을 꽂으면 **상대 화면에도 즉시 반영**되고, 깃발은 **플레이어별 색**(나=파랑, 상대=주황)으로 누가 찾았는지 보인다. 지뢰에 **먼저 깃발을 꽂은 사람이 그 지뢰를 차지**(상대는 못 뺏음). **모든 지뢰가 차지되면 종료**, 더 많이 차지한 쪽 승(동점=무승부). → 빠르게 열고 먼저 찜하는 속도 싸움
- 진행률 바 / 타이머 / 결과를 실시간 동기화 (온라인은 Firebase, 오프라인은 Mock)

> **온라인 상태**: Firebase SDK(FirebaseFirestore)가 프로젝트에 추가되면 자동으로 실제 온라인 매칭이 켜집니다. 없으면 항상 Mock(오프라인)으로 폴백. 셋업은 [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md).

---

## 계정 연동 & 데이터 동기화

기본은 **익명 로그인**이라 설치하면 바로 플레이할 수 있다. 단 익명 상태의 기록은 **그 기기에만** 저장되므로 기기를 바꾸거나 앱을 지우면 사라진다. **"내 정보 → 계정 연동"**에서 Apple 또는 Google로 로그인하면 데이터가 클라우드(`users/{uid}`)에 백업되어 **다른 기기에서도 복구**된다.

### 지원 로그인
- **Sign in with Apple** (`AppleAuthService`) · **Google 로그인** (`GoogleAuthService`, GoogleSignIn SDK)
- 익명 계정을 그대로 **승격(link)**하거나, 이미 그 계정이 있으면 **전환(signIn)**. 공통 흐름은 `AccountAuth.swift`의 `firebaseLinkOrSignIn`.

### 보호되는 데이터
| 보호됨 (`users/{uid}`에 백업) | 보호 안 됨 (기기 전용) |
|------------------------------|------------------------|
| 닉네임 | 진동·화면 테마 설정 |
| 난이도별 솔로 기록(시간·횟수) | 진행 중인 게임 상태 |
| 대전 전적(승/패/무) | 멀티 매치(일회용) |
|  | 온라인 랭킹 `scores` (deviceId 기준, 별도) |

### 병합 정책 — 어느 쪽도 버리지 않음
같은 계정으로 여러 기기에서 로그인하면 데이터를 **덮어쓰지 않고 합친다** (`RankingStore.merge`):
- **기록**: 합집합(중복 제거) → 양쪽 모두 유지
- **전적**: 다른 기기면 합산, 같은 기기 재로그인이면 `max`(2배 방지)
- **닉네임**: 직접 설정한 쪽 우선

### 설정 (콘솔/Xcode)
- Firebase Console ▸ Authentication ▸ **Apple / Google provider 활성화**
- Firestore 규칙(`mineappdatabase`)에 본인만 접근:
  ```
  match /users/{uid} {
    allow read, write: if request.auth != null && request.auth.uid == uid;
  }
  ```
- **Apple**: Xcode "Sign in with Apple" capability (실기기 빌드 시 App ID에 자동 등록)
- **Google**: `GoogleService-Info.plist`에 `CLIENT_ID` + 루트 `Info.plist`에 URL scheme(`REVERSED_CLIENT_ID`)

> 관련 파일: `AppleAuthService` · `GoogleAuthService` · `AccountAuth` · `Ranking.swift`(`UserBackupService` 백업/복원) · `StartView.swift`(ProfileView 연동 UI)

---

## 조작법

| 동작 | 방법 |
|------|------|
| 칸 열기 | 탭 |
| 깃발 꽂기/빼기 | 길게 누르기 (롱프레스) |
| 주변 일괄 열기 | 열린 숫자 칸 탭 (주변 깃발 수 == 숫자일 때) |
| 같은 판 다시 | 상단 표정 버튼 탭 |
| 홈으로 | 좌상단 홈 버튼 |
| 난이도 선택 | 시작 화면(홈)에서 카드/시트로 선택 |

---

## 실행 방법

### Xcode
```bash
open MineApp.xcodeproj
```
시뮬레이터 선택 후 `⌘R`.

### 명령줄 빌드 & 실행
```bash
xcodebuild -scheme MineApp -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 16' build

xcrun simctl boot "iPhone 16" 2>/dev/null; open -a Simulator
xcrun simctl install booted "$(find ~/Library/Developer/Xcode/DerivedData/MineApp-*/Build/Products/Debug-iphonesimulator -name MineApp.app -maxdepth 1)"
xcrun simctl launch booted com.imjaehyeog.MineApp
```

---

## 로직 검증 (헤드리스 셀프테스트)

UI 없이 게임 규칙을 자동 검증(시뮬레이터에서 실행).
```bash
# 게임 로직 검증 (첫 클릭 안전, 지뢰 수, 숫자 정확성, 승/패 등)
xcrun simctl launch --console-pty booted com.imjaehyeog.MineApp --selftest

# Firestore 온라인 매칭 통합 테스트 (Firebase 설정 이후에만 동작)
xcrun simctl launch --console-pty booted com.imjaehyeog.MineApp --matchtest
```

---

## 프로젝트 구조 (요약)

```
MineApp/
├── MineAppApp.swift          # 앱 진입점 (다크 모드 강제, Firebase configure, --selftest/--matchtest 훅, 화면 방향)
├── StartView.swift           # 홈/시작 화면 (RootView 전환, 난이도·모드·규칙 선택)
├── ContentView.swift         # 싱글/오프라인 판코드 게임 화면 (반응형 보드)
├── BoardView.swift           # 보드 그리드 렌더링
├── CellView.swift            # 한 칸 렌더링 (탭=열기 / 롱프레스=깃발)
├── GameModel.swift           # ⭐ 게임 로직 (지뢰 배치/오픈/판정/시드/판코드/기록)
│
├── Multiplayer.swift         # 멀티 공용 타입 + MatchService 프로토콜 + MockMatchService(오프라인 봇)
├── FirebaseMatchService.swift# 온라인 매칭(Firestore) — SDK 있으면 자동 활성
├── RaceViewModel.swift       # 레이스 진행/승패 (GameModel + MatchService 결합)
├── MultiplayerView.swift     # 레이스 UI (검색→레이스→결과)
│
├── Haptics.swift             # 햅틱 헬퍼
├── SelfTest.swift            # 게임 로직 헤드리스 검증
└── MatchSelfTest.swift       # Firestore 매칭 통합 테스트
```

자세한 파일별 역할·데이터 흐름은 [`ARCHITECTURE.md`](ARCHITECTURE.md) 참고.

---

## 요구 사항
- iOS 17.0+
- Xcode 16+
- (온라인 멀티) Firebase 프로젝트 + `GoogleService-Info.plist` + FirebaseFirestore SPM

---
🤖 Generated with [Claude Code](https://claude.com/claude-code)
</content>
</invoke>
