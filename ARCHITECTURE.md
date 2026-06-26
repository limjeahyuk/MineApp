# MineApp 코드 구조 (ARCHITECTURE)

> 개발할 때 "이 기능이 어디서 처리되나"를 빠르게 찾기 위한 문서.
> 기능 목록·실행법은 [`README.md`](README.md), 앞으로의 기획은 [`기획노트.md`](기획노트.md).

---

## 0. 폴더 구조 (기능별)

`MineApp/` 안의 모든 `.swift`는 기능별 폴더로 묶여 있다.
(Xcode **동기화 그룹**이라 폴더만 만들면 자동으로 빌드에 포함된다 — `project.pbxproj` 수정 불필요.)

```
MineApp/
├─ App/          진입·시스템 — MineAppApp · AppTracking(ATT) · DeepLink(초대 링크)
├─ Core/         엔진·공용  — GameModel(규칙 엔진) · Theme(색상) · Haptics
├─ Home/         홈·네비    — StartView(RootView·홈·설정·내정보)
├─ Game/         클래식 보드 — ContentView · BoardView · CellView · AutoFlagDock
├─ Multiplayer/  실시간 대전 — Multiplayer(타입·Mock) · FirebaseMatchService · RaceViewModel · MultiplayerView · MultiplayerMenuView
├─ Modes/
│   ├─ Treasure/ 보물찾기   — TreasureModel · TreasureView · TreasureBoardView · TreasureRaceViewModel · TreasureMultiplayerView
│   └─ Touch/    너에게 닿기를(협동) — TouchModel · TouchBoardView · TouchMultiplayerView · TouchRaceViewModel · TouchCoopSimView
├─ Ranking/      랭킹·백업  — Ranking(Store·Service·UserBackup) · RankingView
├─ Shop/         상점·수익화 — ShopView(가챠) · Store(IAP) · RewardedAds(AdMob) · ConverterCountdownBanner
├─ Progression/  성장요소   — AchievementsView · Title(칭호) · GoldenMineIcon · CharacterView*
├─ Auth/         로그인·계정 — AppleAuthService · GoogleAuthService · AccountAuth · AccountDeletion
├─ Tutorial/     튜토리얼   — TutorialView
├─ DevTools/     개발용 셀프테스트(디버그 플래그) — SelfTest · MatchSelfTest
│
└─ (제자리 유지) Assets.xcassets · GoogleService-Info.plist · MineApp.entitlements · MineApp.storekit
```

> `*` **`CharacterView`(+`CharacterOutfit`)** 는 현재 `#Preview("캐릭터 시안")`에서만 쓰이는 **미연결 아바타 시안**이다 — 실제 화면 어디에도 붙어 있지 않다. 추후 캐릭터 기능에 연결하거나 제거 대상.

---

## 1. 큰 그림

```
RootView (StartView.swift)
 ├─ 홈 화면 없음(launch == nil) → StartView : 게임/난이도/모드/규칙 선택
 └─ launch 선택됨 → 게임 화면 분기 (GameLaunch enum)
      ├─ .solo            → ContentView               (지뢰찾기 혼자)
      ├─ .quickRace       → MultiplayerView(.quick)   (자동 대기열, 규칙 선택)
      ├─ .bot             → MultiplayerView(.bot)     (오프라인 봇)
      ├─ .hostRoom        → MultiplayerView(.host)    (방 만들기)
      ├─ .joinRoom        → MultiplayerView(.join)    (코드로 참가)
      ├─ .treasureSolo    → TreasureView              (보물찾기 혼자 연습)
      └─ .treasureOnline  → TreasureMultiplayerView   (보물찾기 온라인: 랜덤·방·코드)
```

> 보물찾기도 **멀티 메뉴 안**에 통합됨 — 홈에는 솔로/멀티 두 카드만 두고, 멀티 시트에서 게임(지뢰찾기·보물찾기)을 먼저 고른다.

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
- `.speed` — 지뢰 아닌 칸 전부 열면 승. 지뢰 밟으면 `gameOver`(사망).
- `.score` (지뢰 사냥) — 지뢰 밟아도 안 죽고 `exploded`로 −1 페널티. 모든 지뢰를 정답 깃발로 표시 + 오답 0이면 승(`checkScoreWin`).
- 점수: `score = correctFlags - wrongFlags - explodedMines`

### 판 코드 / 기록
- `makeCode(difficulty:seed:)` → `"I-3F8A2C"` (난이도 글자 + 시드 base36). `parse(code:)`로 역변환.
- `loadCode(_:)` — 코드로 같은 판 불러오기.
- `bestTime(forCode:)` / `recordWin()` — 코드별 개인 최고 시간 `UserDefaults` 저장.

### 난이도 (`Difficulty` enum)
`beginner / intermediate / expert / ultimate` — 각각 `rows / cols / mineCount / prefersLandscape / code`(코드 접두 글자) 정의.

---

## 3. 멀티플레이

### `Multiplayer.swift` — 공용 타입 + 추상화
- `RaceRule` — `.speed` / `.score`(지뢰 사냥), 표시용 title/subtitle.
- `MatchInfo` — 서버가 양쪽에 동일 전달: `seed / difficulty / safeR / safeC / opponentName / rule`.
- `OpponentStatus` — 상대 진행률·phase·시간·점수.
- `RaceMode` — 레이스 진입 방식: `.quick(d,rule) / .bot(d,rule) / .host(d,rule) / .join(code)`.
- `MatchError` — `roomNotFound / roomFull / cancelled`.
- `RoomCode` — 헷갈리는 글자(0·O·1·I·L) 제외 6자리 코드 생성/정규화.
- **`MatchService` (프로토콜)** — 매칭/동기화 추상화:
  - `find(difficulty:rule:)` 자동 대기열(같은 난이도·규칙끼리 매칭) / `createRoom(difficulty:rule:)` 방 만들기 / `joinRoom(code:)` 참가
  - `beginRace()` / `report(progress:phase:elapsed:score:)` / `leave()`
  - 콜백: `onOpponent`(상대 상태), `onRoomCode`(발급된 코드)
- **`MockMatchService`** — 오프라인 구현. 봇이 18~34초 사이 랜덤 완주 시뮬레이션. 코드 입력해도 봇과 매칭.

### `FirebaseMatchService.swift` — 온라인 구현
- `#if canImport(FirebaseFirestore)` 가드. **SDK가 추가되면 자동 컴파일·활성화**, 없으면 통째로 꺼짐.
- Firestore `matches` 컬렉션에 방/대기열 문서를 쓰고 스냅샷 리스너로 상대 동기화.

### `RaceViewModel.swift` — 레이스 한 판의 두뇌
- `GameModel`(로컬 보드) + `MatchService`(상대)를 결합.
- `Flow`: `.searching → .racing → .finished`.
- 내 진행률 계산(`myProgress`: 스피드=열린 안전칸 비율 / 점수=정답 깃발 비율)을 `report`로 상대에 전송.
- 로컬 승/패(`handleLocal`) + 상대 완주(`handleOpponent`) → `finish(win/lose)`.
- `rematch()` / `leave()`.

### `MultiplayerView.swift` — 레이스 UI
- `makeService(for:)` 에서 **서비스 자동 선택**: 봇이면 Mock, 그 외엔 Firebase(가능할 때) / 없으면 Mock.
- 검색 화면 → 진행률 바 + 보드 → 결과 화면.

---

## 4. 화면 / 입력

- **`StartView.swift`** — 홈. `RootView`가 `GameLaunch`로 화면 전환. **솔로 / 멀티** 두 카드 + 아이콘 행(가이드·랭킹·업적·내정보·환경설정). 솔로 → 난이도 선택 시트(`DifficultyPicker`). 멀티 → `MultiplayerMenuView`(전용 페이지, `fullScreenCover`). `ProfileView`(내 정보) / `SettingsView`(닉네임·테마·햅틱) 시트 포함.
- **`MultiplayerMenuView.swift`** — 멀티 전용 페이지. 상단 네비바(뒤로·제목·코인) + **게임 스위처(지뢰찾기/보물찾기/너에게 닿기를)**. 지뢰찾기는 **종류(스피드/지뢰 대결/합동)·난이도를 한 카드**에 묶고(합동은 `RaceRule.allowedDifficulties`로 **고급·최고급만**), 그 아래 대전 방식을 부제 달린 리스트(랜덤 매칭·봇·방 만들기·코드 참가)로 편다. 보물찾기·너에게 닿기를는 안내 + 랜덤·방 만들기·코드 참가(보물찾기는 혼자 연습 추가).
- **`RankingView.swift`** — 랭킹. 상단 **[솔로 랭킹 | 대전·협동] 세그먼트**. 솔로는 난이도별 내 기록 + 전체 온라인 랭킹(좌우 스와이프), 대전·협동은 대전 승패 전적 + 협동(너에게 닿기를) 최고 기록·전체 등수.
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
| 난이도 크기·지뢰 수 추가/변경 | `Core/GameModel.swift` → `Difficulty` enum |
| 새 승리 규칙(모드) 추가 | `Multiplayer/Multiplayer.swift` `RaceRule` + `Core/GameModel` `reveal`/`check*Win` |
| 첫 클릭 안전 범위 변경 | `Core/GameModel.swift` `placeMines(safeR:safeC:)` |
| 판 코드 형식 변경 | `Core/GameModel.swift` `makeCode` / `parse` |
| 칸 색·모양 | `Game/CellView.swift` |
| 보드 레이아웃·스크롤 | `Game/BoardView.swift` / `Game/ContentView.swift` |
| 홈 화면 카드·버튼 | `Home/StartView.swift` |
| 매칭(온라인) 로직 | `Multiplayer/FirebaseMatchService.swift` |
| 봇 난이도/완주 시간 | `Multiplayer/Multiplayer.swift` `MockMatchService` |
| 레이스 승패·진행률 | `Multiplayer/RaceViewModel.swift` |
| 화면 방향 | `App/MineAppApp.swift` `setAppOrientation` / `Difficulty.prefersLandscape` |
| 칭호·업적 추가/조건 변경 | `Progression/Title.swift` `Title.all`(카탈로그) + 평가는 `Ranking/Ranking.swift` `goalProgress`/`refreshAchievements` |
| 이름 밑 칭호 배지 | `Progression/Title.swift` `TitleBadgeView`(이름 문자열로 희귀도 색 복원) |

---

## 8. 칭호 / 업적 (Title / Achievement)

도전과제를 깨거나 코인으로 사서 얻는 **칭호**를 닉네임 밑에 작게 표시한다. **색상 테마(스킨) 시스템과 같은 패턴**(보유=id 집합, 코인 구매, 영구 자산+클라우드 백업).

- **`Title.swift`** — 순수 데이터. `Title`(id·name·rarity·source·hint·hidden) + `Goal`(업적 조건) + `TitleSource`(starter/achievement/purchase) + `TitleRarity`(색). 전체 카탈로그는 **`Title.all` 한 곳**(추가는 여기 한 줄). `Title.byName`은 랭킹/멀티가 주고받는 이름 문자열에서 희귀도 색을 복원한다. `TitleBadgeView`가 이름 밑 배지(공용).
- **`Ranking.swift`(`RankingStore`)** — 보유(`unlockedTitleIDs`)·장착(`equippedTitleID`)·누적 카운터(`goldenMinesFound`·`gachaDraws`·`gachaJackpots`·`bestWinStreak`·`touchClears`)를 보관. `goalProgress`가 통계로 진행도를 계산하고, `refreshAchievements()`가 충족된 업적을 해금(통계 바뀌는 모든 지점에서 호출: 솔로 클리어·대전·협동·황금지뢰·뽑기). `equip`/`purchaseTitle`(=`purchaseTheme` 복제). 모두 UserDefaults + (Apple 연동 시) `users/{uid}`에 union 백업.
- **`AchievementsView.swift`** — 홈 아이콘 행의 **업적** 진입. `[도전과제|칭호]` 세그먼트. 도전과제는 진행 바·해금, 칭호는 착용/코인 구매(상점 테마 갤러리 패턴). 해금 시 `RootView`가 `pendingUnlockToast`를 보고 상단 `TitleUnlockBanner`를 띄운다.
- **노출 위치(이름 밑 배지)** — 대전 `MultiplayerView`, 협동 `TouchMultiplayerView`, 보물 `TreasureMultiplayerView`, 랭킹 `RankingView`, 내 정보 `ProfileView`. 멀티는 Firestore `matches` 문서의 `players[id]`에 `"title"` 필드를, 랭킹은 `scores`/`touchScores` 문서에 `"title"` 필드를 더해 전달한다(**기존 보안 규칙으로 충분 — 필드 추가일 뿐**).
</content>
