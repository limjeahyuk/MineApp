# MineApp 코드 구조 (ARCHITECTURE)

> 개발할 때 "이 기능이 어디서 처리되나"를 빠르게 찾기 위한 문서.
> 기능 목록·실행법은 [`README.md`](README.md), 앞으로의 기획은 [`기획노트.md`](기획노트.md).

---

## 1. 큰 그림

```
RootView (StartView.swift)
 ├─ 홈 화면 없음(launch == nil) → StartView : 난이도/모드/규칙 선택
 └─ launch 선택됨 → 게임 화면 분기 (GameLaunch enum)
      ├─ .solo        → ContentView          (혼자)
      ├─ .quickRace   → MultiplayerView(.quick)  (자동 대기열)
      ├─ .bot         → MultiplayerView(.bot)    (오프라인 봇)
      ├─ .hostRoom    → MultiplayerView(.host)   (방 만들기)
      └─ .joinRoom    → MultiplayerView(.join)   (코드로 참가)
```

- **싱글**과 **멀티**는 같은 `GameModel`(게임 규칙 엔진)을 공유한다.
- 멀티는 그 위에 `RaceViewModel` + `MatchService`(매칭/동기화)를 얹는다.
- 모든 보드는 **시드(seed)** 로 결정적 생성 → 같은 시드 = 같은 보드 (멀티 동기화·판 코드 공유의 핵심).

---

## 2. 핵심 엔진 — `GameModel.swift` ⭐

게임 규칙 전부를 담은 `@MainActor ObservableObject`. UI는 여기 상태만 그린다.

### 상태(@Published)
- `grid: [[Cell]]` — 보드. `Cell`: `isMine / isRevealed / isFlagged / exploded / adjacent`
- `state: GameState` — `.ready`(첫 클릭 전) → `.playing` → `.won` / `.lost`
- `elapsed: Int` — 경과 초 (타이머)
- `difficulty: Difficulty` — 바꾸면 `didSet`에서 새 판 (단, 내부 재설정 중엔 억제)

### 시드 & 보드 생성
- `SeededGenerator` — SplitMix64 결정적 난수. 같은 시드 → 같은 지뢰 배치.
- 싱글: `startSeeded(seed:)` — **빈 보드로 시작**, 지뢰는 **첫 클릭 때** 배치(첫 클릭 안전). 시드만 보관.
- 멀티: `startSeededGame(seed:safeR:safeC:rule:)` — 공유 시드 + 지정 안전칸으로 **즉시 동일 보드 생성**(동시 출발).
- `startSolo(difficulty:)` — 홈에서 고른 난이도로 새 판(자동 재시작 억제).

### 사용자 동작
- `reveal(r,c)` — 칸 열기. 이미 열린 숫자면 `chord`(주변 일괄 오픈). 지뢰면 규칙에 따라 사망 또는 −1.
- `toggleFlag(r,c)` — 깃발 토글.
- `chord` / `floodReveal` / `placeMines` — 내부 보조.

### 승리 규칙 (`rule: RaceRule`)
- `.speed` — 각자 같은 시드 보드를 **따로** 푼다. 지뢰 아닌 칸 다 열면 `state = .won`(`checkWin`), 먼저 끝낸 사람 승. 지뢰 밟으면 `gameOver`(사망). 완료 시 남은 지뢰 자동 깃발 + 최고 기록 갱신.
- `.score` (지뢰 대결) — **하나의 보드를 실시간 공유**(`shared = true`). 열기·깃발이 양쪽 동기화. 자세한 건 아래 [지뢰 대결: 실시간 공유 보드].

### 지뢰 대결: 실시간 공유 보드 (`shared` 모드) ⭐
- `Cell.flagOwner: FlagOwner?`(`.me`/`.opponent`) — 깃발 소유자(색). `myMineFlags`/`oppMineFlags` = 각자 차지한 지뢰 수(= 점수).
- **로컬 동작 → 전송**: `reveal`/`chord`가 이번에 새로 연 칸을 버퍼(`pendingSafe`/`pendingExploded`)에 모아 `flushPendingReveals()` → `onPushReveal`. `toggleFlag`는 소유 규칙(상대 깃발 못 건드림, 내 것만 토글) 적용 후 `onPushFlag`.
- **원격 동작 → 반영**: `applySharedState(_:)` — 열림·터진지뢰는 합집합으로 병합, **상대 깃발만** 반영(내 깃발은 로컬 우선=낙관적, 깜빡임 방지).
- **종료**: `checkClaimEnd()` — 모든 지뢰가 해소(차지+실수로 열림 = `mineCount`)되면 `state = .won`. 승패는 `RaceViewModel`이 `myMineFlags` vs `oppMineFlags` 비교(win/lose/draw). 공유 보드라 양쪽 계산이 일치.
- 지뢰 밟아도 사망 없음(공유 보드에서 `exploded` = 누구 점수도 아닌 채 해소).
- 점수(스피드/오프라인용): `score = correctFlags - wrongFlags - explodedMines`

### 판 코드 / 기록
- `makeCode(difficulty:seed:)` → `"I-3F8A2C"` (난이도 글자 + 시드 base36). `parse(code:)`로 역변환.
- `loadCode(_:)` — 코드로 같은 판 불러오기.
- `bestTime(forCode:)` / `recordWin()` — 코드별 개인 최고 시간 `UserDefaults` 저장.

### 난이도 (`Difficulty` enum)
`beginner / intermediate / expert / ultimate` — 각각 `rows / cols / mineCount / prefersLandscape / code`(코드 접두 글자) 정의.

---

## 3. 멀티플레이

### `Multiplayer.swift` — 공용 타입 + 추상화
- `RaceRule` — `.speed`(먼저 클리어) / `.score`(지뢰 대결: 보드 끝났을 때 더 많이 찾은 쪽 승), 표시용 title/subtitle.
- `RaceResult` — `.win` / `.lose` / `.draw`(지뢰 대결 동점).
- `MatchInfo` — 서버가 양쪽에 동일 전달: `seed / difficulty / safeR / safeC / opponentName / rule`.
- `OpponentStatus` — 상대 진행률·phase·시간·점수.
- `RaceMode` — 레이스 진입 방식: `.quick / .bot / .host(d,rule) / .join(code)`.
- `MatchError` — `roomNotFound / roomFull / cancelled`.
- `RoomCode` — 헷갈리는 글자(0·O·1·I·L) 제외 6자리 코드 생성/정규화.
- **`MatchService` (프로토콜)** — 매칭/동기화 추상화:
  - `find(difficulty:)` 자동 대기열 / `createRoom(difficulty:rule:)` 방 만들기 / `joinRoom(code:)` 참가
  - `beginRace()` / `report(progress:phase:elapsed:score:)` / `leave()`
  - 콜백: `onOpponent`(상대 상태), `onRoomCode`(발급된 코드)
- **`MockMatchService`** — 오프라인 구현. 봇이 18~34초 사이 랜덤 완주 시뮬레이션. 코드 입력해도 봇과 매칭.

### `FirebaseMatchService.swift` — 온라인 구현
- `#if canImport(FirebaseFirestore)` 가드. **SDK가 추가되면 자동 컴파일·활성화**, 없으면 통째로 꺼짐.
- Firestore `matches` 컬렉션에 방/대기열 문서를 쓰고 스냅샷 리스너로 상대 동기화.
- **공유 보드(지뢰 대결)는 하이브리드 동기화**:
  - **매칭·진행률 = Firestore** `matches`(지연·쓰기량 둔감).
  - **보드(열기·깃발) = Realtime Database** `boards/<matchId>` (`reveal/<idx>`, `exploded/<idx>`, `flags/<idx>=ownerId`). 지연 ~20~80ms + 쓰기당 과금 없음.
  - `pushReveal`/`pushFlag`와 보드 구독은 `#if canImport(FirebaseDatabase)`로 **RTDB 우선, 없으면 Firestore 폴백**(폴백은 무료 쓰기 한도 주의).
  - 리스너가 `SharedBoardState`로 파싱(내 id면 `myFlags`, 아니면 `oppFlags`) → `onRemoteBoard`.
- `SharedBoardState`(Multiplayer.swift) = `revealed/exploded/myFlags/oppFlags`.
- ⚠️ RTDB 활성화는 사용자 콘솔 작업 — [`MULTIPLAYER_SETUP.md`](MULTIPLAYER_SETUP.md) "Realtime Database 활성화" 참고.

### `RaceViewModel.swift` — 레이스 한 판의 두뇌
- `GameModel`(로컬 보드) + `MatchService`(상대)를 결합.
- `Flow`: `.searching → .racing → .finished`.
- 내 진행률 계산(`myProgress`: 스피드=열린 안전칸 비율 / 점수=정답 깃발 비율)을 `report`로 상대에 전송.
- 로컬 보드 완료(`handleLocal`) + 상대 완료(`handleOpponent`) → `finish(...)`.
  - 스피드: 먼저 끝낸 쪽 승/진 쪽 패.
  - 지뢰 대결: 누군가 보드를 끝낸 순간 `scoreResult(내 점수, 상대 점수)`로 win/lose/draw.
- `rematch()` / `leave()`.

### `MultiplayerView.swift` — 레이스 UI
- `makeService(for:)` 에서 **서비스 자동 선택**: 봇이면 Mock, 그 외엔 Firebase(가능할 때) / 없으면 Mock.
- 검색 화면 → 진행률 바 + 보드 → 결과 화면.

---

## 4. 화면 / 입력

- **`StartView.swift`** — 홈. `RootView`가 `GameLaunch`로 화면 전환. 난이도 카드 + "함께하기"(멀티/방 코드) + 난이도/규칙 선택 시트(`DifficultyPicker`).
- **`ContentView.swift`** — 싱글/오프라인 판코드 게임 화면. 반응형 보드(화면 너비에 맞춰 칸 크기 조절, 큰 판은 스크롤), 좌상단 홈 버튼, 대전 모드일 때만 판 코드 패널.
- **`BoardView.swift`** — 그리드 레이아웃.
- **`CellView.swift`** — 한 칸. 탭=열기, 롱프레스=깃발. 숫자 색상·지뢰·깃발·오답(❌) 렌더.
- **`Haptics.swift`** — 햅틱 피드백 헬퍼.

## 5. 앱 진입 / 시스템

- **`MineAppApp.swift`**
  - `@main`, `RootView`를 다크 모드 강제로 띄움.
  - `AppDelegate` — Firebase `configure()`, 화면 방향 잠금(`orientationLock`). 최고급=가로, 그 외=세로.
  - `setAppOrientation(_:)` — 방향 회전 공용 헬퍼.
  - `--selftest` → `SelfTest.run()`, `--matchtest` → `MatchSelfTest.run()` 훅.

## 6. 테스트

- **`SelfTest.swift`** — UI 없는 게임 로직 검증(첫 클릭 안전, 지뢰 수, 숫자 정확성, 깃발 카운트, 승/패, 시드 결정성 등). `--selftest`로 실행, 끝나면 `exit()`.
- **`MatchSelfTest.swift`** — Firestore 매칭 통합 테스트. `--matchtest`(Firebase 설정 후).

---

## 7. 자주 바꾸는 곳 빠른 참조

| 하고 싶은 것 | 볼 파일 / 심볼 |
|---|---|
| 난이도 크기·지뢰 수 추가/변경 | `GameModel.swift` → `Difficulty` enum |
| 새 승리 규칙(모드) 추가 | `Multiplayer.swift` `RaceRule` + `GameModel` `reveal`/`checkWin`/`checkClaimEnd` + `RaceViewModel` |
| 실시간 공유 보드 동기화 | `GameModel` `applySharedState`/`pushReveal·Flag` + `FirebaseMatchService` `pushReveal`/`pushFlag`/`beginRace` |
| 깃발 색(소유자) | `CellView.flagColor` + `Cell.flagOwner` |
| 첫 클릭 안전 범위 변경 | `GameModel.placeMines(safeR:safeC:)` |
| 판 코드 형식 변경 | `GameModel.makeCode` / `parse` |
| 칸 색·모양 | `CellView.swift` |
| 보드 레이아웃·스크롤 | `BoardView.swift` / `ContentView.swift` |
| 홈 화면 카드·버튼 | `StartView.swift` |
| 매칭(온라인) 로직 | `FirebaseMatchService.swift` |
| 봇 난이도/완주 시간 | `Multiplayer.swift` `MockMatchService` |
| 레이스 승패·진행률 | `RaceViewModel.swift` |
| 화면 방향 | `MineAppApp.swift` `setAppOrientation` / `Difficulty.prefersLandscape` |
</content>
