# 실시간 멀티(판 코드로 친구 초대) — 작업 노트 / 이어서 하기

> 작업 중간에 멈춘 상태를 정리한 문서입니다. 다음에 이 파일부터 읽고 이어가면 됩니다.
> (작성: 2026-06-16)

---

## 1. 이번에 완료한 것 (이미 커밋됨)

- **시작 페이지 추가** — `MineApp/Home/StartView.swift`
  - `RootView`: 시작 화면 ↔ 게임/멀티 화면 전환 (`GameLaunch` enum으로 분기)
  - `StartView`: "지뢰 찾기" 타이틀 + 초급/중급/고급/최고급 카드(탭하면 혼자 시작)
  - "함께하기" 영역: **멀티플레이 레이스** / **판 코드 대전** 버튼 → 누르면 난이도 선택 시트 → 시작
  - `DifficultyPicker`: 멀티/대전 시작 전 난이도 선택 시트
- **게임 내부 탭 제거** — `MineApp/Game/ContentView.swift`
  - 혼자/대전 모드 피커, 난이도 피커(세그먼트), 인게임 멀티 버튼 모두 제거
  - 좌상단 **홈 버튼**(`goHome`) 추가, `initialDifficulty` / `initialMode` 파라미터로 시작
  - 대전 모드일 때만 판 코드 패널 표시 (`showVersusPanel`)
- **모델/공용 헬퍼**
  - `GameModel.startSolo(difficulty:)`, `GameModel.startVersus(difficulty:)` — 홈에서 난이도 골라 시작
  - `setAppOrientation(_:)` (`MineApp/App/MineAppApp.swift`) — 혼자·대전·멀티 공용 화면 방향 헬퍼
- 검증: iOS 시뮬레이터 빌드 성공, 셀프테스트 102 PASS / 0 FAIL, 홈 화면 렌더 확인

---

## 2. 지금 "멀티"가 실제로 어떻게 동작하는지 (중요)

| 기능 | 현재 상태 |
|------|-----------|
| **멀티플레이 레이스** | **진짜 사람과 매칭 안 됨.** `MockMatchService`(가짜 봇)가 18~34초 사이 랜덤하게 완주하는 걸 시뮬레이션. 이름도 가짜 목록에서 추출. |
| **판 코드 대전** | **완전 오프라인.** 랜덤 보드를 코드(예: `I-3F8A2C`)로 압축 → 친구에게 직접 전달 → 같은 보드 생성 → 각자 풀고 **기록(시간) 비교**. 실시간 연결 없음. |
| **FirebaseMatchService** (진짜 온라인) | 코드는 작성돼 있으나 **비활성**. `#if canImport(FirebaseFirestore)` 가드 → Firebase SDK가 없어 통째로 꺼짐. 현재는 항상 Mock으로 폴백. |

---

## 3. 결정된 다음 방향: **판 코드로 친구 초대(실시간 방)**

코드(방 번호)를 공유 → 친구가 입력해 **같은 방에 입장** → **실시간 대결**.
실시간 동기화가 필요하므로 **서버(Firebase Firestore)** 사용. 기존 매칭 골격을 "방 코드" 방식으로 확장.

### 진행 상황 (2026-06-16 갱신)

- ✅ **방 코드 매칭 코드 작업 완료** — `createRoom`/`joinRoom` 추가(프로토콜·Mock·Firebase), `RoomCode`(6자리), 매칭 오류 타입.
- ✅ **UI 연결 완료** — 홈 "친구와 대전" → 방 만들기(코드 발급·복사·공유)/코드로 참가, 레이스 화면 재사용, 참가 시 방향 보정.
- ✅ 검증 — 오프라인(Mock) 빌드 성공, 셀프테스트 116 PASS / 0 FAIL.
- ⏳ **남은 것 = 사용자 작업**: Firebase 콘솔 셋업(아래 1번) + SDK 추가 + Firestore 복합 색인. 끝나면 코드 수정 없이 자동 활성화.

### 구현 To-Do

1. **Firebase 셋업 (사용자 직접 작업)** — `MULTIPLAYER_SETUP.md` 참고
   - Firebase 콘솔에서 프로젝트 생성 (번들 ID `com.imjaehyeog.MineApp`)
   - `GoogleService-Info.plist` 다운로드 → `MineApp/MineApp/`에 추가(타깃 체크)
   - SPM으로 `firebase-ios-sdk`의 **FirebaseFirestore** 추가
   - Firestore 데이터베이스 생성(개발 중 테스트 모드)
   - ※ 계정/콘솔 작업은 사용자만 가능. 이후 코드 조정은 함께.

2. **"방 코드" 매칭 추가 (코드 작업)** — `MineApp/Multiplayer/FirebaseMatchService.swift`
   - 현재는 *대기열 자동 매칭*(같은 난이도면 아무나). 이를 **방 코드 기반**으로 확장:
     - **방 만들기**: 6자리 등 방 코드 생성 → `matches` 문서에 `roomCode` 필드 + `status=waiting` 저장, 호스트는 코드를 화면에 표시
     - **방 참가**: 입력한 코드로 `whereField("roomCode", ==:)` 조회 → 트랜잭션으로 점유 → `status=active`
   - `MatchService` 프로토콜에 `createRoom(difficulty:) -> code` / `joinRoom(code:) -> MatchInfo` 같은 메서드 추가(또는 `find` 분기). `MockMatchService`에도 더미 구현 필요(오프라인 빌드 유지용).

3. **UI 연결** — `MineApp/Home/StartView.swift`, `MineApp/Multiplayer/MultiplayerView.swift`
   - 홈의 "판 코드 대전"(또는 새 "친구 대전") → 난이도 선택 후 **[방 만들기] / [코드로 참가]** 선택
   - 방 만들기: 코드 표시 + "상대 대기 중…" → 입장 시 레이스 시작
   - 코드로 참가: 코드 입력 → 매칭되면 레이스 시작
   - 레이스 화면은 기존 `MultiplayerView` 재사용(진행률 바/타이머/결과 그대로)

4. **레이스 동기화** — 대부분 재사용 가능
   - 같은 `seed` → `GameModel.startSeededGame(seed:safeR:safeC:)`로 양쪽 동일 보드
   - 진행률/결과는 `RaceViewModel` + `FirebaseMatchService.report/beginRace`로 이미 동기화 골격 있음

---

## 4. 관련 파일 지도

- `MineApp/Multiplayer/Multiplayer.swift` — `MatchService` 프로토콜, `MockMatchService`(오프라인 봇), 공유 타입(`MatchInfo` 등)
- `MineApp/Multiplayer/FirebaseMatchService.swift` — 온라인 매칭(현재 *대기열* 방식 → **방 코드로 확장 대상**)
- `MineApp/Multiplayer/RaceViewModel.swift` — 레이스 진행/승패 판정
- `MineApp/Multiplayer/MultiplayerView.swift` — 레이스 UI (검색→레이스→결과)
- `MineApp/Home/StartView.swift` — 홈/진입(멀티·대전 버튼, 난이도 시트)
- `MineApp/Game/ContentView.swift` — 혼자/오프라인 판 코드 대전 게임 화면
- `MULTIPLAYER_SETUP.md` — Firebase 셋업 단계별 가이드

---

## 5. 아직 결정 안 한 것 (다음에 정할 것)

- 기존 **오프라인 판 코드(기록 경쟁)**를 유지할지 / 실시간 방으로 **대체**할지 / **둘 다** 둘지
- 멀티 난이도에 **최고급(가로 화면)** 포함을 계속 둘지
- **봇(MockMatchService)**을 "연습 모드"로 남길지, 숨길지
- 방 코드 형식(6자리 숫자? 영숫자?), 방 만료/정리 규칙
