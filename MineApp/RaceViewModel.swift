import SwiftUI
import Combine

/// 레이스 한 판의 진행을 관리. 로컬 GameModel + MatchService를 묶어
/// 매칭→레이스→결과 흐름과 승패 판정을 담당한다.
@MainActor
final class RaceViewModel: ObservableObject {
    enum Flow { case searching, racing, finished }

    @Published private(set) var flow: Flow = .searching
    @Published private(set) var opponent = OpponentStatus()
    @Published private(set) var result: RaceResult?
    @Published private(set) var match: MatchInfo?
    @Published private(set) var roomCode: String?      // 방 만들기 시 발급된 코드
    @Published private(set) var failure: MatchError?   // 매칭 실패(코드 오류 등)

    let game = GameModel()
    private let service: MatchService
    private var mode: RaceMode = .quick(.beginner, .speed)
    private var cancellables = Set<AnyCancellable>()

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

        // 지뢰 대결(공유 보드): 내 동작을 상대에게 내보내고, 상대 동작을 내 보드에 반영한다.
        game.onPushReveal = { [weak self] safe, exploded in self?.service.pushReveal(safe, exploded: exploded) }
        game.onPushFlag = { [weak self] index, set in self?.service.pushFlag(index, set: set) }
        service.onRemoteBoard = { [weak self] board in self?.game.applySharedState(board) }
    }

    /// 내 진행률 0~1 = 보드 완료도(열린 안전칸 비율). 두 모드 공통 — 진행바는 "보드가 얼마나 끝났나"를 보여준다.
    /// (지뢰 대결에서 점수=찾은 지뢰는 별도 숫자로 표시)
    var myProgress: Double {
        let total = game.rows * game.cols - game.difficulty.mineCount
        guard total > 0 else { return 0 }
        let opened = game.grid.reduce(0) { $0 + $1.lazy.filter { $0.isRevealed && !$0.isMine }.count }
        return min(1, Double(opened) / Double(total))
    }

    /// 지뢰 대결 모드의 내 점수 = 내가 차지한 지뢰 수(공유 보드)
    var myScore: Int { game.rule == .score ? game.myMineFlags : game.score }
    /// 지뢰 대결 모드의 상대 점수 = 상대가 차지한 지뢰 수(공유 보드에서 바로 보임)
    var opponentScore: Int { game.rule == .score ? game.oppMineFlags : opponent.score }

    /// 진행바에 표시할 내 진행률 0~1.
    /// 스피드 = 보드 완료율(연 안전칸 비율), 지뢰 대결 = 차지한 지뢰 비율(찾은 지뢰 ÷ 전체 지뢰).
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
        roomCode = nil
        failure = nil
        opponent = OpponentStatus()
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.matchInfo(for: mode)
                self.match = info
                self.game.difficulty = info.difficulty
                // 지뢰 대결은 한 보드를 실시간 공유한다.
                self.game.startSeededGame(seed: info.seed, safeR: info.safeR, safeC: info.safeC,
                                          rule: info.rule, shared: info.rule == .score)
                self.flow = .racing
                self.service.beginRace()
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

    func rematch() {
        service.leave()
        // 참가(코드)는 방이 이미 소비됐으므로 매칭된 난이도로 자동 매칭 전환
        switch mode {
        case .join: start(.quick(match?.difficulty ?? .intermediate, match?.rule ?? .speed))
        default:    start(mode)
        }
    }

    func leave() {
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

    private func finish(_ r: RaceResult) {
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
