import SwiftUI
import Combine

/// 보물찾기 온라인 진입 방식.
enum TreasureRaceEntry: Equatable {
    case quick                 // 랜덤 매칭(아무나)
    case host                  // 방 만들기 → 코드 발급
    case join(code: String)    // 코드로 참가
}

/// 보물찾기 "같은 보드 레이스" 진행 관리. 로컬 TreasureModel + MatchService를 묶어
/// 매칭→레이스→결과 흐름과 승패를 담당한다. (RaceViewModel의 보물찾기 판)
///
/// 미니스위퍼 대전과 달리 보드를 실시간 공유하지 않는다 — 양쪽이 같은 시드의 동일 보드를
/// 각자 풀고, 진행률(중앙 보물까지의 근접도)과 승패 신호만 주고받는다.
@MainActor
final class TreasureRaceViewModel: ObservableObject {
    enum Flow { case searching, racing, finished }

    @Published private(set) var flow: Flow = .searching
    @Published private(set) var opponent = OpponentStatus()
    @Published private(set) var result: RaceResult?
    @Published private(set) var roomCode: String?      // 방 만들기 시 발급된 코드
    @Published private(set) var failure: MatchError?   // 매칭 실패(코드 오류 등)
    @Published private(set) var rematching = false     // 같은 상대와 재대결 합의를 기다리는 중
    @Published private(set) var opponentName = "상대"
    /// 상대가 장착한 칭호 — 닉네임 밑 배지. 없으면 "".
    @Published private(set) var opponentTitle = ""
    @Published private(set) var opponentLeft = false   // 상대가 도중에 나감(부전승)
    @Published private(set) var opponentFailedByMines = false  // 상대가 지뢰를 너무 많이 밟아 자멸(나의 승)

    let game = TreasureModel(size: 51)
    private let service: MatchService
    private var entry: TreasureRaceEntry = .quick
    private var cancellables = Set<AnyCancellable>()

    init(service: MatchService) {
        self.service = service

        service.onRoomCode = { [weak self] code in self?.roomCode = code }

        // 로컬 보드 변화 → 뷰 갱신 + 내 진행률 보고
        game.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)
        game.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.reportProgress() }
            .store(in: &cancellables)

        // 보물 발견(승) 감지
        game.$state
            .sink { [weak self] state in self?.handleLocal(state) }
            .store(in: &cancellables)

        service.onOpponent = { [weak self] status in self?.handleOpponent(status) }
        service.onOpponentLeft = { [weak self] in self?.handleOpponentLeft() }

        // 공유 보드: 내가 연 칸/터뜨린 지뢰를 상대에게 보내고, 상대 동작을 내 보드에 반영한다.
        game.onPushReveal = { [weak self] safe, exploded in self?.service.pushReveal(safe, exploded: exploded) }
        service.onRemoteBoard = { [weak self] board in self?.game.applyRemote(board) }

        // 자동깃발: 보유 인벤토리에서 채우고 쓸 때마다 영구 차감한다(startShared가 supplier를 읽는다).
        game.autoFlagSupplier = { RankingStore.shared.ownedFlags }
        game.onConsumeAutoFlag = { _ = RankingStore.shared.consumeFlag() }
        // 변환기: 자동깃발과 동일 패턴. 활성 중 깃발로 찾은 지뢰를 황금지뢰로 바꾼다.
        game.converterSupplier = { RankingStore.shared.ownedConverters }
        game.onConsumeConverter = { _ = RankingStore.shared.consumeConverter() }
        game.onGoldenMineFound = {   // 변환기로 만든 황금지뢰를 깃발로 발견하면 개당 코인 보상
            RankingStore.shared.awardGoldenMine()
            Haptics.notify(.success)
        }
    }

    func start(_ entry: TreasureRaceEntry) {
        self.entry = entry
        flow = .searching
        result = nil
        roomCode = nil
        failure = nil
        opponent = OpponentStatus()
        opponentLeft = false
        opponentFailedByMines = false
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.matchInfo(for: entry)
                self.opponentName = info.opponentName
                self.opponentTitle = info.opponentTitle
                // 같은 시드 + 반대 꼭짓점(호스트=좌상단, 게스트=우하단)으로 공유 보드 시작
                self.game.startShared(seed: info.seed, asHost: info.isHost)
                self.flow = .racing
                self.service.beginRace()
            } catch is CancellationError {
                // 취소됨 — 화면 닫힘에 맡김
            } catch {
                self.failure = (error as? MatchError) ?? .roomNotFound
            }
        }
    }

    // 보물찾기는 보드가 고정(size 51)이라 difficulty/rule은 placeholder — 시드만 사용한다.
    private func matchInfo(for entry: TreasureRaceEntry) async throws -> MatchInfo {
        switch entry {
        case .quick:          return try await service.find(difficulty: .beginner, rule: .speed)
        case .host:           return try await service.createRoom(difficulty: .beginner, rule: .speed)
        case .join(let code): return try await service.joinRoom(code: code)
        }
    }

    /// "다시하기". 코드로 만난 상대(host/join)는 같은 상대와 자동 재대결, 랜덤은 새 상대를 찾는다.
    func rematch() {
        switch entry {
        case .host, .join: startRematch()
        case .quick:       service.leave(); start(.quick)
        }
    }

    /// 같은 상대와 재대결 — 서버 핸드셰이크(양쪽이 모두 누르면 성사)를 기다린다.
    private func startRematch() {
        flow = .searching
        rematching = true
        result = nil; roomCode = nil; failure = nil
        opponent = OpponentStatus(); opponentLeft = false; opponentFailedByMines = false
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.service.rematch()
                self.opponentName = info.opponentName
                self.opponentTitle = info.opponentTitle
                self.rematching = false
                self.game.startShared(seed: info.seed, asHost: info.isHost)
                self.flow = .racing
                self.service.beginRace()
            } catch is CancellationError {
                self.rematching = false
            } catch MatchError.cancelled {
                self.rematching = false
            } catch {
                self.rematching = false
                self.failure = (error as? MatchError) ?? .opponentLeft
            }
        }
    }

    func leave() { service.leave() }

    private func handleLocal(_ state: GameState) {
        guard flow == .racing, result == nil else { return }
        if state == .won {
            service.report(progress: 1, phase: .won, elapsed: game.elapsed, score: 0)
            finish(.win)   // 보물을 먼저 열면 승
        } else if state == .lost, game.failedByMines {
            // 지뢰를 너무 많이 밟아 자멸 → 상대에게 알리고 패배(상대가 보물로 이긴 경우는 handleOpponent가 처리).
            service.report(progress: game.progress, phase: .lost, elapsed: game.elapsed, score: 0)
            finish(.lose)
        }
    }

    // 진행률 보고는 진행바용이라 잦게 보내면 낭비 — 최소 간격으로 묶는다(승리는 handleLocal에서 즉시).
    private var lastReport = Date.distantPast
    private func reportProgress() {
        guard flow == .racing, result == nil else { return }
        let now = Date()
        guard now.timeIntervalSince(lastReport) >= 0.5 else { return }
        lastReport = now
        service.report(progress: game.progress, phase: .playing, elapsed: game.elapsed, score: 0)
    }

    private func handleOpponent(_ status: OpponentStatus) {
        opponent = status
        guard flow == .racing, result == nil else { return }
        if status.phase == .won { finish(.lose) }          // 상대가 먼저 보물 발견 → 패
        else if status.phase == .lost {                    // 상대가 지뢰 5번 밟고 자멸 → 승
            opponentFailedByMines = true
            finish(.win)
        }
    }

    private func handleOpponentLeft() {
        guard flow == .racing, result == nil else { return }
        opponentLeft = true
        finish(.win)   // 상대 이탈 → 부전승
    }

    private func finish(_ r: RaceResult) {
        result = r
        flow = .finished
        switch r {
        case .win:  Haptics.notify(.success)
        case .lose: Haptics.notify(.error)
        case .draw: Haptics.notify(.warning)
        }
    }
}
