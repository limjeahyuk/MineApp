import SwiftUI
import UIKit

// MARK: - "너에게 닿기를" 협동 화면

/// 상대 검색 → 함께 길 뚫기(안개 보드) → 두 사람이 닿으면 둘 다 성공 → 결과.
/// 진입(랜덤·방 만들기·코드 참가)은 홈의 멀티 메뉴에서 고르고 `GameLaunch.touchOnline`으로 들어온다.
struct TouchMultiplayerView: View {
    @StateObject private var vm: TouchRaceViewModel
    @State private var flagMode = true   // 기본 깃발 모드 — 탭=깃발, 길게=칸 열기
    @State private var probing = false   // 자동깃발 아이템 발동 대기
    @State private var converterActive = false   // 변환기 발동 후 3초간 활성(도크 강조용)
    @State private var reviewing = false   // 결과창 대신 안개 걷힌 보드로 "어떻게 만났는지" 복기 중
    let entry: TouchEntry
    let onClose: () -> Void

    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)
    private let accent = Color(red: 0.40, green: 0.70, blue: 0.55)

    init(entry: TouchEntry, onClose: @escaping () -> Void) {
        self.entry = entry
        self.onClose = onClose
        _vm = StateObject(wrappedValue: TouchRaceViewModel(service: Self.makeService()))
    }

    private static func makeService() -> MatchService {
        #if canImport(FirebaseFirestore)
        return FirebaseMatchService(kind: "touch")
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
            // 아이템 서랍(우측 엣지) — 자동깃발 + 확성기(협동 전용)를 같은 서랍에 담는다.
            if vm.flow == .racing {
                AutoFlagDock(tickets: vm.game.autoFlagTickets,
                             isPlaying: vm.game.state == .playing && !vm.game.stunned,
                             usesEdgeDrawer: true,
                             probing: $probing,
                             drawerBottomPadding: 40,
                             megaphoneTickets: vm.game.megaphoneTickets,
                             onMegaphone: { vm.game.useMegaphone() },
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
            if flow == .racing { reviewing = false }   // 재대결로 다시 시작 → 복기 해제
        }
        .onChange(of: vm.game.stunned) { _, stunned in if stunned { probing = false } }
    }

    private var stunBanner: some View {
        VStack {
            HStack(spacing: 8) {
                Text("💥").font(.system(size: 18))
                Text("지뢰! 잠깐 멈춤… (파트너 깃발 1개 떨어짐)")
                    .font(.system(size: 13, weight: .bold))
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
                    // 재대결 중엔 코드를 다시 띄우지 않는다 — 같은 파트너와 바로 이어 붙는다.
                    Text("같은 파트너와 다시 시작할게요")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                } else if case .host = entry {
                    roomCodeBlock
                } else {
                    Text("서로 길을 뚫어 만나면 둘 다 성공이에요")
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
        if vm.rematching { return "파트너를 기다리는 중…" }
        switch entry {
        case .host:  return "파트너 입장을 기다리는 중…"
        case .join:  return "방에 입장 중…"
        case .quick: return "함께할 사람을 찾는 중…"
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
                    ShareLink(item: "‘너에게 닿기를’ 같이 해요! 방 코드: \(code)\n\(InviteLink.webURL(game: .touch, code: code))") {
                        Label("공유", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(Theme.text)
                    }
                }
                Text("친구가 이 코드를 입력하면 함께 시작돼요")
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

    // MARK: 플레이

    /// 자동깃발 발동 중 보이는 숫자 칸을 탭하면 호출 — 주변 지뢰에 깃발을 꽂고 발동을 끈다.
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

    private var raceView: some View {
        VStack(spacing: 10) {
            raceTopBar
            TouchBoardView(game: vm.game, flagMode: flagMode, pings: vm.pings,
                           probeMode: probing, onProbe: handleProbe, reveal: reviewing)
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
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(Theme.text)
                Spacer()
                flagToggle
            }
            HStack(spacing: 6) {
                Text("🤝").font(.system(size: 13))
                Text("\(vm.opponentName)와 길을 뚫어 만나기")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .lineLimit(1)
                TitleBadgeView(name: vm.opponentTitle, size: 8)   // 파트너 칭호 배지
                Spacer()
                if vm.game.minesHit > 0 {
                    Text("💣 \(vm.game.minesHit)")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(oppColor)
                }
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

    private func resultOverlay(_ result: RaceResult) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(result == .win ? "🤝" : "🌫️").font(.system(size: 54))
                Text(result == .win ? "서로에게 닿았어요!" : "아쉽게 끝났어요")
                    .font(.system(size: 23, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(resultSubtitle(result))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                if result == .win { recordBlock }

                // 만남(승리)일 때만 — 안개 걷힌 보드에서 "어떻게 만났는지" 다시 본다.
                if result == .win {
                    Button {
                        withAnimation { reviewing = true }
                    } label: {
                        Label("보드 보기", systemImage: "map.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(accent)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 12)
                                .stroke(accent.opacity(0.6), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }

                Button {
                    vm.rematch()
                } label: {
                    Text("다시 하기")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 12).fill(accent))
                }
                .buttonStyle(.plain)
                .padding(.top, result == .win ? 0 : 6)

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
                    .background(Capsule().fill(accent))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 34)
        }
    }

    private var recordBlock: some View {
        VStack(spacing: 3) {
            Text("걸린 시간 \(timeLabel(vm.game.elapsed))")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(accent)
            if let best = RankingStore.shared.touchBest {
                Text("최고 기록 \(timeLabel(best))")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func resultSubtitle(_ result: RaceResult) -> String {
        if vm.opponentLeft { return "상대가 나가서 함께 도달하지 못했어요" }
        return result == .win ? "둘이 길을 이어 만났어요 🎉" : "다시 도전해 보세요"
    }

    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}
