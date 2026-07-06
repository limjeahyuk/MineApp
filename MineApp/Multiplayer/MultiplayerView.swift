import SwiftUI
import UIKit

/// 멀티플레이(레이스) 전체 화면: 상대 검색 → 레이스 → 결과
struct MultiplayerView: View {
    @StateObject private var vm: RaceViewModel
    // 대전은 시작 시 첫 칸이 이미 열려 있으므로 깃발 모드를 기본값으로 둔다.
    @State private var flagMode = true
    // 핀치 줌 상태. 실제 @State로 들고 있어야 대전 중 잦은 화면 갱신에도 확대가 풀리지 않는다.
    @State private var boardZoomed = false
    // 자동깃발(아이템) 발동 대기 — 켜지면 숫자 칸 탭이 자동깃발로 간다.
    @State private var probing = false
    @State private var converterActive = false   // 변환기 발동 후 3초간 활성(도크 강조용)
    @Environment(\.scenePhase) private var scenePhase   // 백그라운드 동안 자리비움을 세지 않기 위함
    let mode: RaceMode
    let onClose: () -> Void

    private let appBackground = Theme.bg
    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let coopColor = Color(red: 0.22, green: 0.72, blue: 0.55)   // 합동 = 함께(초록)

    /// 진입한 모드의 규칙(매칭 전에도 안다 — quick/bot/host는 규칙을 들고 들어온다. join은 매칭 후 확인).
    private var modeRule: RaceRule? {
        switch mode {
        case .quick(_, let r), .bot(_, let r), .host(_, let r): return r
        case .join: return nil
        }
    }
    /// 진입 단계(매칭 전)부터 합동인지 — 검색 화면 문구용
    private var isCoopLaunch: Bool { modeRule == .coop }
    /// 매칭 후 합동 모드인지 — 레이스/결과 화면용(join 포함)
    private var isCoop: Bool { vm.match?.rule == .coop }

    init(mode: RaceMode, onClose: @escaping () -> Void) {
        self.mode = mode
        self.onClose = onClose
        _vm = StateObject(wrappedValue: RaceViewModel(service: Self.makeService(for: mode)))
    }

    /// 봇전은 전용 봇 서비스, Firebase SDK가 없으면 오프라인 목 상대, 그 외에는 실제 온라인 매칭.
    private static func makeService(for mode: RaceMode) -> MatchService {
        if case .bot(_, let rule) = mode {
            return BotMatchService(rule: rule)
        }
        #if canImport(FirebaseFirestore)
        return FirebaseMatchService()
        #else
        return MockMatchService()
        #endif
    }

    var body: some View {
        ZStack {
            appBackground.ignoresSafeArea()

            switch vm.flow {
            case .searching: searchingView
            case .starting: startingView
            case .racing, .finished: raceView
            }

            // 자동깃발 아이템 — 솔로처럼 초급·중급은 우하단 플로팅, 고급·최고급은 오른쪽 엣지 서랍.
            if vm.flow == .racing {
                AutoFlagDock(tickets: vm.game.autoFlagTickets,
                             isPlaying: vm.game.state == .playing,
                             usesEdgeDrawer: vm.game.difficulty == .expert || vm.game.difficulty == .ultimate,
                             probing: $probing,
                             drawerBottomPadding: vm.game.difficulty.prefersLandscape ? 40 : 96,
                             converterTickets: vm.game.converterTickets,
                             onConverter: fireConverter,
                             converterActive: converterActive)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }

            // 변환기 발동 카운트다운 배너 — 보드 위에 잠깐(입력은 통과).
            ConverterCountdownBanner(active: converterActive)

            if vm.flow == .finished, let result = vm.result {
                resultOverlay(result)
                    .transition(.opacity)
            }

            // 자리비움 경고 배너 (레이스 중에만)
            if vm.flow == .racing, vm.afkWarning {
                afkWarningBanner
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: vm.afkWarning)
        .onAppear { vm.start(mode) }
        .onDisappear { vm.leave() }
        // 자리비움 항복 등으로 화면을 자동으로 닫아야 할 때
        .onChange(of: vm.shouldExit) { _, exit in
            if exit { onClose() }
        }
        // 레이스가 아니면(검색·종료·재매칭) 자동깃발 발동 대기를 해제한다.
        .onChange(of: vm.flow) { _, flow in
            if flow != .racing { probing = false }
        }
        // 백그라운드(전화·알림)에 있던 시간은 자리비움으로 세지 않는다 → 돌아와도 즉시 항복 안 됨.
        .onChange(of: scenePhase) { _, phase in
            vm.setSceneActive(phase == .active)
        }
        // 코드로 참가는 매칭 전 난이도를 모르므로, 매칭되면 보드 방향을 맞춘다.
        .onChange(of: vm.match?.difficulty) { _, diff in
            if let diff { setAppOrientation(diff.prefersLandscape ? bigBoardOrientations : .portrait) }
        }
    }

    // MARK: 상대 검색 중

    @ViewBuilder
    private var searchingView: some View {
        if let failure = vm.failure {
            matchFailedView(failure)
        } else {
            VStack(spacing: 20) {
                Spacer()
                ProgressView().scaleEffect(1.6).tint(Theme.textSecondary)
                Text(searchingTitle)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Theme.text)

                if vm.rematching {
                    // 재대결 중엔 코드를 다시 띄우지 않는다 — 같은 상대와 바로 이어 붙는다.
                    Text(isCoop ? "같은 파트너와 다시 시작할게요" : "같은 상대와 다시 시작할게요")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                } else if case .host = mode {
                    roomCodeBlock
                } else {
                    Text(isCoopLaunch ? "같은 보드를 둘이서 함께 푸는 협동" : "같은 보드로 동시에 겨루는 레이스")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                }

                Spacer()
                Button("취소", action: onClose)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
                    .padding(.bottom, 24)
            }
        }
    }

    private var searchingTitle: String {
        if vm.rematching { return isCoop ? "파트너를 기다리는 중…" : "상대를 기다리는 중…" }
        switch mode {
        case .bot:   return isCoopLaunch ? "봇 파트너와 준비 중…" : "봇과 매칭 중…"
        case .host:  return isCoopLaunch ? "파트너 입장을 기다리는 중…" : "상대 입장을 기다리는 중…"
        case .join:  return "방에 입장 중…"
        case .quick: return isCoopLaunch ? "함께할 파트너를 찾는 중…" : "상대를 찾는 중…"
        }
    }

    /// 방 코드 표시 + 공유 — 친구에게 코드를 불러주면 [코드로 참가]로 들어온다.
    @ViewBuilder
    private var roomCodeBlock: some View {
        if let code = vm.roomCode {
            VStack(spacing: 10) {
                Text("방 코드")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Text(code)
                    .font(.system(size: 34, weight: .heavy, design: .monospaced))
                    .tracking(6)
                    .foregroundColor(Theme.text)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.fill))
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = code
                        Haptics.tap()
                    } label: {
                        Label("복사", systemImage: "doc.on.doc")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                    ShareLink(item: "지뢰찾기 대전에 들어와요! 방 코드: \(code)\n\(InviteLink.webURL(game: .mine, code: code))") {
                        Label("공유", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                }
                .padding(.top, 2)
                Text("친구가 이 코드를 입력하면 대결이 시작돼요")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .padding(.top, 2)
            }
        } else {
            Text("방을 만드는 중…")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private func matchFailedView(_ error: MatchError) -> some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundColor(Color(red: 0.95, green: 0.45, blue: 0.30))
            Text(error.errorDescription ?? "매칭에 실패했어요")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(Theme.text)
                .multilineTextAlignment(.center)
            Spacer()
            Button("돌아가기", action: onClose)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(maxWidth: .infinity).frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 12).fill(meColor))
                .padding(.horizontal, 36)
                .padding(.bottom, 24)
        }
    }

    // MARK: 매칭 성사 — 시작 카운트다운

    /// 상대를 만났음을 알리고 잠깐 카운트다운하는 인트로(갑자기 시작하지 않도록).
    private var startingView: some View {
        VStack(spacing: 22) {
            Spacer()
            Text(isCoop ? "파트너를 만났어요!" : "상대를 만났어요!")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(Theme.text)

            // 상대 카드 — 이름 + 칭호 배지
            VStack(spacing: 8) {
                Image(systemName: isCoop ? "person.2.fill" : "person.fill")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(isCoop ? coopColor : oppColor)
                    .frame(width: 64, height: 64)
                    .background(Circle().fill(Theme.fill))
                Text(vm.match?.opponentName ?? (isCoop ? "파트너" : "상대"))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(Theme.text)
                TitleBadgeView(name: vm.match?.opponentTitle ?? "", size: 9)
            }

            // 카운트다운 숫자
            Text("\(vm.startCountdown)")
                .font(.system(size: 64, weight: .heavy, design: .rounded))
                .foregroundColor(isCoop ? coopColor : meColor)
                .monospacedDigit()
                .id(vm.startCountdown)   // 숫자가 바뀔 때마다 전환 애니메이션
                .transition(.scale.combined(with: .opacity))

            Text(isCoop ? "잠시 후 함께 시작합니다" : "잠시 후 시작합니다")
                .font(.system(size: 14))
                .foregroundColor(Theme.textSecondary)
            Spacer()
        }
        .animation(.easeOut(duration: 0.2), value: vm.startCountdown)
    }

    // MARK: 레이스

    private var raceView: some View {
        VStack(spacing: 10) {
            raceTopBar
            BoardView(game: vm.game, flagMode: flagMode, zoomedIn: $boardZoomed,
                      probeMode: probing, onProbe: handleProbe)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    /// 자동깃발 발동 중 숫자 칸을 탭하면 호출 — 주변 지뢰에 자동 깃발(공유 보드면 내 색으로 차지)을 시도한다.
    private func handleProbe(_ r: Int, _ c: Int) {
        let used = vm.game.useAutoFlag(r, c)
        probing = false
        if used { Haptics.notify(.success) } else { Haptics.tap() }
    }

    /// 변환기 발동 — 3초간 활성화하고 도크를 강조한다. 활성 중이거나 보유가 없으면 무시.
    private func fireConverter() {
        guard !converterActive, vm.game.useConverter() else { return }
        Haptics.notify(.success)
        converterActive = true
        DispatchQueue.main.asyncAfter(deadline: .now() + GameModel.converterDuration) {
            converterActive = false
        }
    }

    private var raceTopBar: some View {
        VStack(spacing: 8) {
            HStack {
                iconButton("xmark", action: onClose)
                Spacer()
                Text(String(format: "%03d", vm.game.elapsed))
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundColor(Color(red: 1.0, green: 0.23, blue: 0.19))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.black))
                Spacer()
                flagToggle
            }
            if isCoop {
                // 합동: 한 보드를 공유하므로 진행바는 하나(공동 진행도) + 파트너 표시.
                progressRow(label: "함께", value: vm.myBarProgress, score: 0, color: coopColor)
                partnerRow
            } else {
                progressRow(label: "나", title: RankingStore.shared.equippedTitleName,
                            value: vm.myBarProgress, score: vm.myScore, color: meColor)
                progressRow(label: vm.match?.opponentName ?? "상대", title: vm.match?.opponentTitle ?? "",
                            value: vm.opponentBarProgress,
                            score: vm.opponentScore, color: oppColor)
            }
        }
    }

    /// 합동: 함께 푸는 파트너 표시 줄
    private var partnerRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(coopColor)
            Text("\(vm.match?.opponentName ?? "파트너")와 함께 푸는 중")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Theme.textSecondary)
            TitleBadgeView(name: vm.match?.opponentTitle ?? "", size: 8)
            Spacer()
        }
    }

    /// 지뢰 사냥 모드 여부 (점수 표시 분기)
    private var isScoreMode: Bool { vm.match?.rule == .score }

    private func progressRow(label: String, title: String = "", value: Double, score: Int, color: Color) -> some View {
        let clamped = max(0, min(1, value))
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                TitleBadgeView(name: title, size: 8)   // 이름 밑 칭호 배지(없으면 안 그림)
            }
            .frame(width: 80, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.fill)
                    Capsule().fill(color)
                        .frame(width: clamped * geo.size.width)
                }
            }
            .frame(height: 10)
            // 진행 퍼센트 — 스피드: 보드 완료율, 지뢰 대결: 차지한 지뢰 비율
            Text("\(Int((clamped * 100).rounded()))%")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(color)
                .frame(width: 40, alignment: .trailing)
                .monospacedDigit()
            if isScoreMode {
                Text("\(score)")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                    .frame(width: 30, alignment: .trailing)
                    .monospacedDigit()
            }
        }
    }

    private func iconButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Theme.fill))
        }
        .buttonStyle(.plain)
    }

    private var flagToggle: some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundColor(flagMode ? .white : Theme.textSecondary)
                .frame(width: 38, height: 38)
                .background(Circle().fill(flagMode
                    ? Color(red: 0.90, green: 0.30, blue: 0.24)
                    : Theme.fill))
        }
        .buttonStyle(.plain)
    }

    // MARK: 결과

    private func resultSubtitle(_ result: RaceResult) -> String {
        if isCoop {
            if vm.opponentLeft { return "파트너가 나가서 게임이 끝났어요" }
            return result == .win ? "둘이서 보드를 모두 풀었어요!" : "지뢰를 밟아 함께 실패했어요"
        }
        if vm.opponentLeft { return "상대가 나가서 승리했어요" }
        if isScoreMode {
            let me = vm.myScore, opp = vm.opponentScore
            switch result {
            case .win:  return "지뢰를 더 많이 찾았어요 (\(me) : \(opp))"
            case .lose: return "상대가 더 많이 찾았어요 (\(me) : \(opp))"
            case .draw: return "같은 수를 찾았어요 (\(me) : \(opp))"
            }
        }
        return result == .win ? "상대보다 먼저 클리어했어요" : "상대가 먼저 끝냈어요"
    }

    private func resultEmoji(_ result: RaceResult) -> String {
        if isCoop {
            if vm.opponentLeft { return "👋" }
            return result == .win ? "🎉" : "💥"
        }
        switch result {
        case .win:  return "🏆"
        case .lose: return "💥"
        case .draw: return "🤝"
        }
    }

    private func resultTitle(_ result: RaceResult) -> String {
        if isCoop {
            if vm.opponentLeft { return "게임 종료" }
            return result == .win ? "함께 클리어!" : "함께 실패"
        }
        switch result {
        case .win:  return "승리!"
        case .lose: return "패배"
        case .draw: return "무승부"
        }
    }

    private func resultOverlay(_ result: RaceResult) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(resultEmoji(result)).font(.system(size: 54))
                Text(resultTitle(result))
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(resultSubtitle(result))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    vm.rematch()
                } label: {
                    Text(isCoop ? "다시 하기" : "다시 매칭")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 12).fill(meColor))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button("나가기", action: onClose)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.textSecondary)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20).fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.fillElevated, lineWidth: 1))
            )
            .padding(36)
        }
    }

    // MARK: 자리비움 경고 배너

    private var afkWarningBanner: some View {
        VStack {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.yellow)
                VStack(alignment: .leading, spacing: 2) {
                    Text("자리를 비우셨나요?")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                    Text("\(afkTimeText(vm.afkRemaining)) 후 항복 · 탭하면 계속하기")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.9))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(red: 0.55, green: 0.25, blue: 0.10))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.yellow.opacity(0.6), lineWidth: 1))
            )
            .contentShape(Rectangle())
            .onTapGesture { Haptics.tap(); vm.stayActive() }   // 보드를 안 건드려도 "계속하기"로 항복 취소
            .padding(.horizontal, 16)
            .padding(.top, 8)
            Spacer()
        }
    }

    /// 남은 초 → "1분 30초" / "45초" 형식
    private func afkTimeText(_ seconds: Int) -> String {
        if seconds >= 60 {
            let m = seconds / 60, s = seconds % 60
            return s > 0 ? "\(m)분 \(s)초" : "\(m)분"
        }
        return "\(seconds)초"
    }
}
