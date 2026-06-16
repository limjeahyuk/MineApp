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
- **두 가지 승리 규칙**
  - **스피드** — 같은 보드를 먼저 다 클리어하면 승 (기본)
  - **지뢰 사냥(score)** — 지뢰를 밟아도 죽지 않고 −1 페널티, 정답 깃발을 더 많이/먼저 꽂으면 승
- 진행률 바 / 타이머 / 결과를 실시간 동기화 (온라인은 Firebase, 오프라인은 Mock)

> **온라인 상태**: Firebase SDK(FirebaseFirestore)가 프로젝트에 추가되면 자동으로 실제 온라인 매칭이 켜집니다. 없으면 항상 Mock(오프라인)으로 폴백. 셋업은 [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md).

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
