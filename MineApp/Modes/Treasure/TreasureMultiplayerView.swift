import SwiftUI
import UIKit

// MARK: - 멀티 레이스 화면

/// 보물찾기 온라인 레이스: 상대 검색 → 같은 보드 레이스 → 결과.
/// 진입(랜덤·방 만들기·코드 참가)은 홈의 멀티 페이지(`MultiplayerMenuView`)에서 고르고,
/// `GameLaunch.treasureOnline`으로 이 화면에 바로 들어온다.
struct TreasureMultiplayerView: View {
    @StateObject private var vm: TreasureRaceViewModel
    @State private var flagMode = true
    @State private var probing = false     // 자동깃발 아이템 발동 대기
    @State private var converterActive = false   // 변환기 발동 후 3초간 활성(도크 강조용)
    @State private var reviewing = false   // 결과창 대신 보드로 "어떻게 진행됐는지" 복기 중
    let entry: TreasureRaceEntry
    let onClose: () -> Void

    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

    init(entry: TreasureRaceEntry, onClose: @escaping () -> Void) {
        self.entry = entry
        self.onClose = onClose
        _vm = StateObject(wrappedValue: TreasureRaceViewModel(service: Self.makeService()))
    }

    private static func makeService() -> MatchService {
        #if canImport(FirebaseFirestore)
        return FirebaseMatchService(kind: "treasure")
        #else
        return MockMatchService()
        #endif
    }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch vm.flow {
            case .searching: searchingView
            case .racing, .finished: raceView
            }
            // 자동깃발 아이템 — 큰 보드라 오른쪽 엣지 서랍으로.
            if vm.flow == .racing {
                AutoFlagDock(tickets: vm.game.autoFlagTickets,
                             isPlaying: vm.game.state == .playing && !vm.game.stunned,
                             usesEdgeDrawer: true,
                             probing: $probing,
                             drawerBottomPadding: 40,
                             converterTickets: vm.game.converterTickets,
                             onConverter: fireConverter,
                             converterActive: converterActive)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }

            // 변환기 발동 카운트다운 배너 — 보드 위에 잠깐(입력은 통과).
            ConverterCountdownBanner(active: converterActive)
            if vm.flow == .finished, let result = vm.result, !reviewing {
                resultOverlay(result).transition(.opacity)
            }
            if vm.flow == .finished, reviewing {
                reviewBar.transition(.opacity)
            }
            if vm.flow == .racing, vm.game.stunned {
                stunBanner.transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.15), value: vm.game.stunned)
        .onAppear { vm.start(entry) }
        .onDisappear { vm.leave() }
        // 레이스가 아니거나 지뢰로 멈춘 동안엔 발동 대기를 해제한다.
        .onChange(of: vm.flow) { _, flow in
            if flow != .racing { probing = false }
            if flow == .racing { reviewing = false }   // 재매칭으로 다시 시작 → 복기 해제
        }
        .onChange(of: vm.game.stunned) { _, stunned in if stunned { probing = false } }
    }

    /// 자동깃발 발동 중 숫자 칸을 탭하면 호출 — 주변 지뢰에 깃발을 꽂고 발동을 끈다.
    private func handleProbe(_ r: Int, _ c: Int) {
        vm.game.useAutoFlag(r, c)
        probing = false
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

    /// 지뢰를 밟아 잠깐 멈춘 동안 표시되는 배너.
    private var stunBanner: some View {
        VStack {
            HStack(spacing: 8) {
                Text("💥").font(.system(size: 18))
                Text("지뢰! 잠깐 멈춤… (\(vm.game.minesHit)/\(TreasureModel.maxMineHits))")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.opacity(0.85)))
            .padding(.top, 10)
            Spacer()
        }
    }

    // MARK: 검색 중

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
                    Text("같은 상대와 다시 시작할게요")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                } else if case .host = entry {
                    roomCodeBlock
                } else {
                    Text("같은 보드에서 먼저 가운데 💎를 여는 사람이 승")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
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
        if vm.rematching { return "상대를 기다리는 중…" }
        switch entry {
        case .host:  return "상대 입장을 기다리는 중…"
        case .join:  return "방에 입장 중…"
        case .quick: return "상대를 찾는 중…"
        }
    }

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
                    ShareLink(item: "보물찾기 대결에 들어와요! 방 코드: \(code)\n\(InviteLink.webURL(game: .treasure, code: code))") {
                        Label("공유", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                }
                Text("친구가 이 코드를 입력하면 대결이 시작돼요")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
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
                .foregroundColor(oppColor)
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

    // MARK: 레이스

    private var raceView: some View {
        VStack(spacing: 10) {
            raceTopBar
            // 게스트(우하단 출발)는 보드를 뒤집어 그려 '내 출발점=좌상단'으로 통일한다.
            TreasureBoardView(game: vm.game, flagMode: flagMode, flipped: vm.game.myStart != (0, 0),
                              probeMode: probing, onProbe: handleProbe, reviewing: reviewing)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var raceTopBar: some View {
        VStack(spacing: 8) {
            HStack {
                iconButton("xmark", action: onClose)
                Spacer()
                Text(timeLabel(vm.game.elapsed))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundColor(Theme.textSecondary)
                Spacer()
                flagToggle
            }
            progressRow(label: "나", title: RankingStore.shared.equippedTitleName,
                        value: vm.game.progress, color: meColor)
            progressRow(label: vm.opponentName, title: vm.opponentTitle,
                        value: vm.game.opponentProgress, color: oppColor)
        }
    }

    private func progressRow(label: String, title: String = "", value: Double, color: Color) -> some View {
        let clamped = max(0, min(1, value))
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                TitleBadgeView(name: title, size: 8)   // 이름 밑 칭호 배지(없으면 안 그림)
            }
            .frame(width: 74, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.fill)
                    Capsule().fill(color).frame(width: clamped * geo.size.width)
                }
            }
            .frame(height: 10)
            Text("\(Int((clamped * 100).rounded()))%")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundColor(color)
                .frame(width: 40, alignment: .trailing)
                .monospacedDigit()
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

    private func resultOverlay(_ result: RaceResult) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(result == .win ? "🏆" : "💎").font(.system(size: 54))
                Text(result == .win ? "승리!" : "패배")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(resultSubtitle(result))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                // 끝난 보드를 다시 펼쳐 "내가/상대가 어디까지 어떻게 갔는지" 본다(승·패 공통).
                Button {
                    withAnimation { reviewing = true }
                } label: {
                    Label("보드 보기", systemImage: "map.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(meColor)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 12)
                            .stroke(meColor.opacity(0.6), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button {
                    vm.rematch()
                } label: {
                    Text("다시 매칭")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 12).fill(meColor))
                }
                .buttonStyle(.plain)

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

    /// 복기 중 화면 하단에 떠서 결과창으로 돌아가는 버튼.
    private var reviewBar: some View {
        VStack {
            Spacer()
            Button {
                withAnimation { reviewing = false }
            } label: {
                Label("결과 보기", systemImage: "rosette")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 22).padding(.vertical, 13)
                    .background(Capsule().fill(meColor))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 34)
        }
    }

    private func resultSubtitle(_ result: RaceResult) -> String {
        if vm.opponentLeft { return "상대가 나가서 승리했어요" }
        if result == .win {
            return vm.opponentFailedByMines ? "상대가 지뢰를 너무 많이 밟았어요" : "보물을 먼저 찾았어요!"
        }
        return vm.game.failedByMines
            ? "지뢰를 \(TreasureModel.maxMineHits)번 밟아 패배했어요"
            : "상대가 먼저 보물을 찾았어요"
    }

    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}
