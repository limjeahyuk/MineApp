import SwiftUI
import Combine

/// 레이스 한 판의 진행을 관리. 로컬 GameModel + MatchService를 묶어
/// 매칭→레이스→결과 흐름과 승패 판정을 담당한다.
@MainActor
final class RaceViewModel: ObservableObject {
    enum Flow { case searching, starting, racing, finished }

    @Published private(set) var flow: Flow = .searching
    @Published private(set) var startCountdown = 3      // 매칭 직후 시작 카운트다운(3→2→1)
    @Published private(set) var opponent = OpponentStatus()
    @Published private(set) var result: RaceResult?
    @Published private(set) var opponentLeft = false   // 상대 이탈로 인한 부전승 여부(결과 문구용)
    @Published private(set) var afkWarning = false      // 자리비움 경고 배너 표시 여부
    @Published private(set) var afkRemaining = 0        // 항복까지 남은 시간(초) — 경고 배너용
    @Published var shouldExit = false                   // 자리비움 항복 등으로 화면을 자동으로 닫아야 할 때
    @Published private(set) var match: MatchInfo?
    @Published private(set) var roomCode: String?      // 방 만들기 시 발급된 코드
    @Published private(set) var failure: MatchError?   // 매칭 실패(코드 오류 등)
    @Published private(set) var rematching = false     // 같은 상대와 재대결 합의를 기다리는 중

    let game = GameModel()
    private let service: MatchService
    private var mode: RaceMode = .quick(.beginner, .speed)
    private var cancellables = Set<AnyCancellable>()
    private var countdownTask: Task<Void, Never>?

    init(service: MatchService) {
        self.service = service

        // 방 코드 발급 → UI에 표시
        service.onRoomCode = { [weak self] code in self?.roomCode = code }

        // 로컬 보드 변화 → 뷰 갱신(내 진행률 등)
        game.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)

        // 변경 적용 후 내 진행률을 상대에게 보고
        game.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.reportProgress() }
            .store(in: &cancellables)

        // 로컬 게임의 승/패 감지
        game.$state
            .sink { [weak self] state in self?.handleLocal(state) }
            .store(in: &cancellables)

        // 상대 상태 수신
        service.onOpponent = { [weak self] status in self?.handleOpponent(status) }

        // 상대가 나가면 즉시 승리(부전승)
        service.onOpponentLeft = { [weak self] in self?.handleOpponentLeft() }

        // 내 조작이 있으면 자리비움 타이머 리셋
        game.onLocalAction = { [weak self] in self?.registerActivity() }

        // 자동깃발: 내(플레이어) 보드는 보유 인벤토리에서 채우고 쓸 때마다 영구 차감한다(봇은 미연결=0).
        game.autoFlagSupplier = { RankingStore.shared.ownedFlags }
        game.onConsumeAutoFlag = { _ = RankingStore.shared.consumeFlag() }
        // 변환기: 자동깃발과 동일 패턴. 활성 중 깃발로 찾은 지뢰를 황금지뢰로 바꾼다(봇은 미연결=0).
        game.converterSupplier = { RankingStore.shared.ownedConverters }
        game.onConsumeConverter = { _ = RankingStore.shared.consumeConverter() }
        game.onGoldenMineFound = {   // 변환기로 만든 황금지뢰를 깃발로 발견하면 개당 코인 보상
            RankingStore.shared.awardGoldenMine()
            Haptics.notify(.success)
        }

        // 지뢰 대결(공유 보드): 내 동작을 상대에게 내보내고, 상대 동작을 내 보드에 반영한다.
        game.onPushReveal = { [weak self] safe, exploded in self?.service.pushReveal(safe, exploded: exploded) }
        game.onPushFlag = { [weak self] index, set in self?.service.pushFlag(index, set: set) }
        service.onRemoteBoard = { [weak self] board in self?.game.applySharedState(board) }
    }

    /// 내 진행률 0~1 = 보드 완료도(열린 안전칸 비율). 두 모드 공통 — 진행바는 "보드가 얼마나 끝났나"를 보여준다.
    /// (지뢰 대결에서 점수=차지한 지뢰−오답 깃발은 별도 숫자로 표시)
    var myProgress: Double {
        let total = game.rows * game.cols - game.difficulty.mineCount
        guard total > 0 else { return 0 }
        let opened = game.grid.reduce(0) { $0 + $1.lazy.filter { $0.isRevealed && !$0.isMine }.count }
        return min(1, Double(opened) / Double(total))
    }

    /// 지뢰 대결 모드의 내 점수 = 차지한 지뢰 − 잘못 꽂은 깃발(맞힌 깃발 +1, 틀린 깃발 −1)
    var myScore: Int { game.rule == .score ? game.myDuelScore : game.score }
    /// 지뢰 대결 모드의 상대 점수 = 상대 차지 지뢰 − 상대 오답 깃발(공유 보드에서 바로 계산)
    var opponentScore: Int { game.rule == .score ? game.oppDuelScore : opponent.score }

    /// 진행바에 표시할 내 진행률 0~1.
    /// 스피드 = 보드 완료율(연 안전칸 비율), 지뢰 대결 = 점수 비율(점수 ÷ 전체 지뢰, 점수=차지한 지뢰−오답 깃발).
    var myBarProgress: Double {
        game.rule == .score ? mineRatio(myScore) : myProgress
    }
    /// 진행바에 표시할 상대 진행률 0~1. (지뢰 대결은 공유 보드라 상대 차지 지뢰를 바로 계산)
    var opponentBarProgress: Double {
        game.rule == .score ? mineRatio(opponentScore) : opponent.progress
    }

    /// 차지한 지뢰 수 → 전체 지뢰 대비 비율 0~1.
    private func mineRatio(_ mines: Int) -> Double {
        let total = game.difficulty.mineCount
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(mines) / Double(total)))
    }

    func start(_ mode: RaceMode) {
        self.mode = mode
        flow = .searching
        result = nil
        opponentLeft = false
        afkWarning = false
        shouldExit = false
        roomCode = nil
        failure = nil
        opponent = OpponentStatus()
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.matchInfo(for: mode)
                self.match = info
                self.game.difficulty = info.difficulty
                // 바로 시작하면 어색하므로, 상대를 만났음을 알리고 잠깐 카운트다운한 뒤 시작한다.
                self.beginStartCountdown(info: info)
            } catch is CancellationError {
                // 취소됨 — 화면 닫힘에 맡김
            } catch {
                self.failure = (error as? MatchError) ?? .roomNotFound
            }
        }
    }

    private func matchInfo(for mode: RaceMode) async throws -> MatchInfo {
        switch mode {
        case .quick(let d, let rule), .bot(let d, let rule): return try await service.find(difficulty: d, rule: rule)
        case .host(let d, let rule):        return try await service.createRoom(difficulty: d, rule: rule)
        case .join(let code):               return try await service.joinRoom(code: code)
        }
    }

    /// 매칭 직후 — 상대를 만났음을 알리는 시작 카운트다운(3→2→1) 후 실제 레이스를 시작한다.
    /// 보드는 카운트다운이 끝난 뒤에 만들어 타이머가 0부터 정확히 시작되게 한다.
    private func beginStartCountdown(info: MatchInfo) {
        countdownTask?.cancel()
        flow = .starting
        startCountdown = 3
        Haptics.tap()
        countdownTask = Task { [weak self] in
            for n in stride(from: 3, through: 1, by: -1) {
                guard let self else { return }
                self.startCountdown = n
                Haptics.tap()
                try? await Task.sleep(nanoseconds: 800_000_000)
                if Task.isCancelled { return }
            }
            self?.beginRace(info: info)
        }
    }

    /// 카운트다운 종료 — 시드 보드를 만들어 레이스를 실제로 시작한다.
    private func beginRace(info: MatchInfo) {
        guard flow == .starting else { return }
        // 지뢰 대결·합동은 한 보드를 실시간 공유한다.
        game.startSeededGame(seed: info.seed, safeR: info.safeR, safeC: info.safeC,
                             rule: info.rule, shared: info.rule.sharesBoard)
        flow = .racing
        service.beginRace()
        startAfkTimer()
    }

    /// "다시하기". 코드로 만난 상대(host/join)는 같은 상대와 자동 재대결하고,
    /// 랜덤/봇은 기존처럼 새 상대를 찾는다.
    func rematch() {
        switch mode {
        case .host, .join: startRematch()
        default:           service.leave(); start(mode)
        }
    }

    /// 같은 상대와 재대결 — 서버 핸드셰이크(양쪽이 모두 누르면 성사)를 기다린다.
    private func startRematch() {
        flow = .searching
        rematching = true
        result = nil
        opponentLeft = false
        afkWarning = false
        shouldExit = false
        roomCode = nil
        failure = nil
        opponent = OpponentStatus()
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.service.rematch()
                self.match = info
                self.rematching = false
                self.game.difficulty = info.difficulty
                self.beginStartCountdown(info: info)
            } catch is CancellationError {
                self.rematching = false
            } catch MatchError.cancelled {
                self.rematching = false   // 내가 화면을 닫음 — 닫힘 흐름에 맡김
            } catch {
                self.rematching = false
                self.failure = (error as? MatchError) ?? .opponentLeft
            }
        }
    }

    func leave() {
        countdownTask?.cancel()
        stopAfkTimer()
        service.leave()
    }

    private func handleLocal(_ state: GameState) {
        guard flow == .racing, result == nil else { return }
        switch state {
        case .won:
            // 보드 완료. 내 최종 진행/점수를 먼저 상대에게 알린 뒤 승패를 정한다.
            service.report(progress: 1, phase: .won, elapsed: game.elapsed, score: myScore)
            if game.rule == .score {
                // 지뢰 대결: 보드가 끝났다(모든 지뢰 차지) → 공유 보드의 차지 수로 비교.
                finish(scoreResult(mine: myScore, opponent: opponentScore))
            } else {
                finish(.win)   // 스피드: 먼저 클리어하면 승
            }
        case .lost:
            service.report(progress: myProgress, phase: .lost, elapsed: game.elapsed, score: myScore)
            finish(.lose)
        default:
            break
        }
    }

    /// 지뢰 대결 승패: 찾은 지뢰(점수)가 많은 쪽 승, 같으면 무승부.
    private func scoreResult(mine: Int, opponent: Int) -> RaceResult {
        if mine > opponent { return .win }
        if mine < opponent { return .lose }
        return .draw
    }

    // 진행률 보고는 진행바용(지연 둔감)이라 동작마다 보내면 Firestore 쓰기 낭비 + 무료 한도 소모.
    // 최소 간격으로 묶어서 보낸다. 승/패 같은 결정적 상태는 handleLocal에서 즉시 보고한다.
    private var lastReport = Date.distantPast
    private let reportInterval: TimeInterval = 0.5

    private func reportProgress() {
        guard flow == .racing, result == nil else { return }
        let now = Date()
        guard now.timeIntervalSince(lastReport) >= reportInterval else { return }
        lastReport = now
        service.report(progress: myProgress, phase: .playing, elapsed: game.elapsed, score: myScore)
    }

    private func handleOpponent(_ status: OpponentStatus) {
        opponent = status
        guard flow == .racing, result == nil else { return }
        // 합동: 승패는 공유 보드로 직접 판정한다. 파트너가 보드를 끝내면 그 마지막 칸들이
        // 공유 보드로 전달돼 내 쪽 checkWin이 함께 승리시키고, 지뢰를 밟으면 exploded가 전달돼
        // 함께 패배시킨다. 그래서 상대의 phase로 결과를 내면(아래) 안 된다(파트너 클리어=내 패배가 돼버림).
        if game.rule == .coop { return }
        if status.phase == .won {
            // 상대가 보드를 먼저 끝냈다.
            if game.rule == .score {
                // 지뢰 대결: 공유 보드의 양쪽 차지 수로 비교(둘 다 같은 보드를 본다).
                finish(scoreResult(mine: myScore, opponent: opponentScore))
            } else {
                finish(.lose)   // 스피드: 상대가 먼저 클리어 → 패배
            }
        }
    }

    /// 상대 이탈. 진행 중일 때만(이미 결과가 정해졌으면 무시).
    /// - 대전(스피드/지뢰 대결): 부전승.
    /// - 합동: 함께 풀어야 끝나므로 파트너가 나가면 한 판은 종료(미클리어). 승리로 치지 않는다.
    private func handleOpponentLeft() {
        guard flow == .racing, result == nil else { return }
        opponentLeft = true
        finish(game.rule == .coop ? .lose : .win)
    }

    // MARK: - 자리비움(AFK) 항복
    // 30초 동안 아무 조작이 없으면 경고 배너를 띄우고, 그로부터 90초(총 120초)가 지나면
    // 항복(패배) 처리하고 매치에서 나간다(상대는 부전승).
    private var afkTimer: Timer?
    private var lastActivity = Date()
    private let afkWarnSeconds: TimeInterval = 30
    private let afkForfeitSeconds: TimeInterval = 120   // 경고(30초) 후 90초

    private func startAfkTimer() {
        lastActivity = Date()
        afkWarning = false
        afkTimer?.invalidate()
        afkTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkAfk() }
        }
    }

    private func stopAfkTimer() {
        afkTimer?.invalidate(); afkTimer = nil
        afkWarning = false
    }

    private func registerActivity() {
        lastActivity = Date()
        if afkWarning { afkWarning = false }
    }

    /// 자리비움 경고에서 "계속하기"를 눌렀을 때 — 자리비움 시계를 리셋한다(부당한 자동 항복 방지).
    func stayActive() { registerActivity() }

    /// 앱이 백그라운드↔포그라운드로 전환될 때 호출.
    /// 백그라운드(전화·알림 등)에 있던 시간을 자리비움으로 세지 않아, 잠깐 나갔다 돌아와도 즉시 항복되지 않게 한다.
    /// - 나갈 때: 자리비움 타이머 정지(백그라운드에선 항복 카운트 안 함).
    /// - 돌아올 때: 레이스 중이면 자리비움 시계를 새로(now부터) 다시 시작.
    func setSceneActive(_ active: Bool) {
        guard flow == .racing, result == nil else { return }
        if active { startAfkTimer() } else { stopAfkTimer() }
    }

    private func checkAfk() {
        guard flow == .racing, result == nil else { stopAfkTimer(); return }
        let idle = Date().timeIntervalSince(lastActivity)
        if idle >= afkForfeitSeconds {
            forfeitByAfk()
        } else if idle >= afkWarnSeconds {
            afkRemaining = max(0, Int((afkForfeitSeconds - idle).rounded(.up)))
            if !afkWarning { afkWarning = true }
        }
    }

    /// 자리비움 항복: 패배로 기록하고 매치에서 나간 뒤(상대는 부전승) 화면을 닫는다.
    private func forfeitByAfk() {
        guard flow == .racing, result == nil else { return }
        stopAfkTimer()
        RankingStore.shared.recordRace(.lose)   // 항복 = 패배 기록
        service.leave()                         // 상대에게 "나감" 전달 → 상대 부전승
        shouldExit = true                       // 뷰가 화면을 닫는다
    }

    private func finish(_ r: RaceResult) {
        stopAfkTimer()
        result = r
        flow = .finished
        RankingStore.shared.recordRace(r)   // 대전 전적(승/패/무) 누적
        switch r {
        case .win:  Haptics.notify(.success)
        case .lose: Haptics.notify(.error)
        case .draw: Haptics.notify(.warning)
        }
    }
}
