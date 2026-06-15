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

    let game = GameModel()
    private let service: MatchService
    private var cancellables = Set<AnyCancellable>()

    init(service: MatchService) {
        self.service = service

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
    }

    /// 내 진행률 0~1 (열린 안전 칸 비율)
    var myProgress: Double {
        let total = game.rows * game.cols - game.difficulty.mineCount
        guard total > 0 else { return 0 }
        let opened = game.grid.reduce(0) { $0 + $1.lazy.filter { $0.isRevealed && !$0.isMine }.count }
        return min(1, Double(opened) / Double(total))
    }

    func start(difficulty: Difficulty) {
        flow = .searching
        result = nil
        opponent = OpponentStatus()
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.service.find(difficulty: difficulty)
                self.match = info
                self.game.difficulty = info.difficulty
                self.game.startSeededGame(seed: info.seed, safeR: info.safeR, safeC: info.safeC)
                self.flow = .racing
                self.service.beginRace()
            } catch {
                // 취소됨 — 화면 닫힘에 맡김
            }
        }
    }

    func rematch(difficulty: Difficulty) {
        service.leave()
        start(difficulty: difficulty)
    }

    func leave() {
        service.leave()
    }

    private func handleLocal(_ state: GameState) {
        guard flow == .racing, result == nil else { return }
        switch state {
        case .won:
            service.report(progress: 1, phase: .won, elapsed: game.elapsed)
            finish(.win)
        case .lost:
            service.report(progress: myProgress, phase: .lost, elapsed: game.elapsed)
            finish(.lose)
        default:
            break
        }
    }

    private func reportProgress() {
        guard flow == .racing, result == nil else { return }
        service.report(progress: myProgress, phase: .playing, elapsed: game.elapsed)
    }

    private func handleOpponent(_ status: OpponentStatus) {
        opponent = status
        guard flow == .racing, result == nil else { return }
        if status.phase == .won { finish(.lose) }   // 상대가 먼저 완료 → 패배
    }

    private func finish(_ r: RaceResult) {
        result = r
        flow = .finished
        Haptics.notify(r == .win ? .success : .error)
    }
}
