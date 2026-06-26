import SwiftUI
import Combine

/// "너에게 닿기를" 온라인 진입 방식.
enum TouchEntry: Equatable {
    case quick                 // 랜덤 매칭(아무나)
    case host                  // 방 만들기 → 코드 발급
    case join(code: String)    // 코드로 참가
}

/// "너에게 닿기를"(협동) 진행 관리. 로컬 TouchModel + MatchService를 묶어
/// 매칭 → 플레이 → 만남(둘 다 성공) 흐름을 담당한다.
///
/// 보물찾기와 달리 승패가 아니라 **협동**이다: 두 사람이 연 칸이 맞닿으면 양쪽 모두 성공하고,
/// 걸린 시간이 공동 기록이 된다. 확성기 핑/깃발 페널티 같은 협동 전용 신호도 여기서 중계한다.
@MainActor
final class TouchRaceViewModel: ObservableObject {
    enum Flow { case searching, racing, finished }

    @Published private(set) var flow: Flow = .searching
    @Published private(set) var opponent = OpponentStatus()
    @Published private(set) var result: RaceResult?
    @Published private(set) var roomCode: String?
    @Published private(set) var failure: MatchError?
    @Published private(set) var rematching = false     // 같은 상대와 재대결 합의를 기다리는 중
    @Published private(set) var opponentName = "상대"
    /// 파트너가 장착한 칭호 — 닉네임 밑 배지. 없으면 "".
    @Published private(set) var opponentTitle = ""
    @Published private(set) var opponentLeft = false
    /// 파트너가 울린 확성기 화살표(잠시 떴다 사라짐). 보드 뷰가 방향을 그린다.
    @Published private(set) var pings: [Ping] = []

    /// mine=true면 내가 울린 핑(확인 표시), false면 파트너가 울린 핑(방향 화살표).
    struct Ping: Identifiable, Equatable { let id = UUID(); let r: Int; let c: Int; var mine = false }

    let game = TouchModel(size: 80)
    private let service: MatchService
    private var entry: TouchEntry = .quick
    private var cancellables = Set<AnyCancellable>()

    init(service: MatchService) {
        self.service = service

        service.onRoomCode = { [weak self] code in self?.roomCode = code }

        // 로컬 보드 변화 → 뷰 갱신 + 내 진행/시간 보고
        game.objectWillChange
            .sink { [weak self] in self?.objectWillChange.send() }
            .store(in: &cancellables)
        game.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.reportProgress() }
            .store(in: &cancellables)

        // 만남(승) 감지
        game.$state
            .sink { [weak self] state in self?.handleLocal(state) }
            .store(in: &cancellables)

        service.onOpponent = { [weak self] status in self?.handleOpponent(status) }
        service.onOpponentLeft = { [weak self] in self?.handleOpponentLeft() }

        // 공유 보드(협동): 내 동작을 파트너에게 보내고, 파트너 동작을 내 보드에 반영한다.
        game.onPushReveal     = { [weak self] safe, exploded in self?.service.pushReveal(safe, exploded: exploded) }
        game.onPushFlag       = { [weak self] idx, set in self?.service.pushFlag(idx, set: set) }
        game.onMineHitPenalty = { [weak self] in self?.service.pushFlagPenalty() }
        game.onMegaphone      = { [weak self] idx in
            self?.service.pushPing(idx)        // 파트너 화면에 방향 화살표로 알림
            self?.showPing(idx, mine: true)    // 울린 나에게도 "사이렌을 울렸다" 표시
        }
        // 자동깃발: 보유 인벤토리에서 채우고 쓸 때마다 영구 차감한다(startShared가 supplier를 읽는다).
        game.autoFlagSupplier = { RankingStore.shared.ownedFlags }
        game.onConsumeAutoFlag = { _ = RankingStore.shared.consumeFlag() }
        // 확성기: 자동깃발과 동일하게 보유 인벤토리에서 채우고 쓸 때마다 영구 차감한다(협동 전용).
        game.megaphoneSupplier = { RankingStore.shared.ownedMegaphones }
        game.onConsumeMegaphone = { _ = RankingStore.shared.consumeMegaphone() }
        // 변환기: 자동깃발과 동일 패턴. 활성 중 내 깃발로 찾은 지뢰를 황금지뢰로 바꾼다.
        game.converterSupplier = { RankingStore.shared.ownedConverters }
        game.onConsumeConverter = { _ = RankingStore.shared.consumeConverter() }
        game.onGoldenMineFound = {   // 변환기로 만든 황금지뢰를 깃발로 발견하면 개당 코인 보상
            RankingStore.shared.awardGoldenMine()
            Haptics.notify(.success)
        }
        service.onRemoteBoard = { [weak self] board in self?.game.applyRemote(board) }
        service.onFlagPenalty = { [weak self] in self?.game.dropRandomFlag() }
        service.onPing        = { [weak self] idx in self?.showPing(idx) }
    }

    func start(_ entry: TouchEntry) {
        self.entry = entry
        flow = .searching
        result = nil; roomCode = nil; failure = nil
        opponent = OpponentStatus(); opponentLeft = false
        pings.removeAll()
        Task { [weak self] in
            guard let self else { return }
            do {
                let info = try await self.matchInfo(for: entry)
                self.opponentName = info.opponentName
                self.opponentTitle = info.opponentTitle
                // 같은 시드 → 양쪽 동일 보드. 시드에서 정한 두 시작점 중 호스트=A, 게스트=B.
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

    // 보드가 고정(80×80)이라 difficulty는 placeholder. 협동이므로 rule=.coop으로 같은 모드끼리만 매칭.
    private func matchInfo(for entry: TouchEntry) async throws -> MatchInfo {
        switch entry {
        case .quick:          return try await service.find(difficulty: .beginner, rule: .coop)
        case .host:           return try await service.createRoom(difficulty: .beginner, rule: .coop)
        case .join(let code): return try await service.joinRoom(code: code)
        }
    }

    /// "다시하기". 코드로 만난 파트너(host/join)는 같은 파트너와 자동 재대결, 랜덤은 새 파트너를 찾는다.
    func rematch() {
        switch entry {
        case .host, .join: startRematch()
        case .quick:       service.leave(); start(.quick)
        }
    }

    /// 같은 파트너와 재대결 — 서버 핸드셰이크(양쪽이 모두 누르면 성사)를 기다린다.
    private func startRematch() {
        flow = .searching
        rematching = true
        result = nil; roomCode = nil; failure = nil
        opponent = OpponentStatus(); opponentLeft = false
        pings.removeAll()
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
            finish(.win)   // 만남 = 둘 다 성공
        }
    }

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
        // 협동: 파트너가 먼저 만남을 감지(won)했으면 나도 함께 성공 처리.
        if status.phase == .won { finish(.win) }
    }

    private func handleOpponentLeft() {
        guard flow == .racing, result == nil else { return }
        opponentLeft = true
        finish(.lose)   // 파트너 이탈 → 함께 도달할 수 없어 종료
    }

    /// 확성기 핑을 5초간 띄운다.
    /// - mine=false: 파트너가 울림 → 그쪽을 가리키는 방향 화살표.
    /// - mine=true: 내가 울림 → "내가 사이렌을 울렸다"는 확인 배너(방향 화살표 없음).
    private func showPing(_ index: Int, mine: Bool = false) {
        let ping = Ping(r: index / game.size, c: index % game.size, mine: mine)
        pings.append(ping)
        if mine { Haptics.notify(.success) } else { Haptics.tap() }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            self?.pings.removeAll { $0.id == ping.id }
        }
    }

    private func finish(_ r: RaceResult) {
        result = r
        flow = .finished
        switch r {
        case .win:
            // 만남 = 공동 성공. "만나기까지 걸린 시간"을 협동 랭킹에 올린다(여기서 1회만 호출됨).
            RankingStore.shared.recordTouch(timeSec: game.elapsed)
            Haptics.notify(.success)
        case .lose: Haptics.notify(.error)
        case .draw: Haptics.notify(.warning)
        }
    }
}
