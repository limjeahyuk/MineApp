import SwiftUI
import UIKit

/// 멀티플레이(레이스) 전체 화면: 상대 검색 → 레이스 → 결과
struct MultiplayerView: View {
    @StateObject private var vm: RaceViewModel
    // 대전은 시작 시 첫 칸이 이미 열려 있으므로 깃발 모드를 기본값으로 둔다.
    @State private var flagMode = true
    let mode: RaceMode
    let onClose: () -> Void

    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)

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
            case .racing, .finished: raceView
            }

            if vm.flow == .finished, let result = vm.result {
                resultOverlay(result)
                    .transition(.opacity)
            }
        }
        .onAppear { vm.start(mode) }
        .onDisappear { vm.leave() }
        // 코드로 참가는 매칭 전 난이도를 모르므로, 매칭되면 보드 방향을 맞춘다.
        .onChange(of: vm.match?.difficulty) { _, diff in
            if let diff { setAppOrientation(diff.prefersLandscape ? .landscapeRight : .portrait) }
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
                ProgressView().scaleEffect(1.6).tint(.white)
                Text(searchingTitle)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)

                if case .host = mode {
                    roomCodeBlock
                } else {
                    Text("같은 보드로 동시에 겨루는 레이스")
                        .font(.system(size: 13))
                        .foregroundColor(Color(white: 0.55))
                }

                Spacer()
                Button("취소", action: onClose)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Color(white: 0.6))
                    .padding(.bottom, 24)
            }
        }
    }

    private var searchingTitle: String {
        switch mode {
        case .bot:   return "봇과 매칭 중…"
        case .host:  return "상대 입장을 기다리는 중…"
        case .join:  return "방에 입장 중…"
        case .quick: return "상대를 찾는 중…"
        }
    }

    /// 방 코드 표시 + 공유 — 친구에게 코드를 불러주면 [코드로 참가]로 들어온다.
    @ViewBuilder
    private var roomCodeBlock: some View {
        if let code = vm.roomCode {
            VStack(spacing: 10) {
                Text("방 코드")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(white: 0.5))
                Text(code)
                    .font(.system(size: 34, weight: .heavy, design: .monospaced))
                    .tracking(6)
                    .foregroundColor(.white)
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Color(white: 0.16)))
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = code
                        Haptics.tap()
                    } label: {
                        Label("복사", systemImage: "doc.on.doc")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    ShareLink(item: "지뢰찾기 대전에 들어와요! 방 코드: \(code)") {
                        Label("공유", systemImage: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
                .padding(.top, 2)
                Text("친구가 이 코드를 입력하면 대결이 시작돼요")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.5))
                    .padding(.top, 2)
            }
        } else {
            Text("방을 만드는 중…")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.55))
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
                .foregroundColor(.white)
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
            BoardView(game: vm.game, flagMode: flagMode)
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .padding(.bottom, 12)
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
            progressRow(label: "나", value: vm.myBarProgress, score: vm.myScore, color: meColor)
            progressRow(label: vm.match?.opponentName ?? "상대", value: vm.opponentBarProgress,
                        score: vm.opponentScore, color: oppColor)
        }
    }

    /// 지뢰 사냥 모드 여부 (점수 표시 분기)
    private var isScoreMode: Bool { vm.match?.rule == .score }

    private func progressRow(label: String, value: Double, score: Int, color: Color) -> some View {
        let clamped = max(0, min(1, value))
        return HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(white: 0.7))
                .lineLimit(1)
                .frame(width: 70, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.18))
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
                .foregroundColor(Color(white: 0.6))
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color(white: 0.16)))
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
                .foregroundColor(flagMode ? .white : Color(white: 0.5))
                .frame(width: 38, height: 38)
                .background(Circle().fill(flagMode
                    ? Color(red: 0.90, green: 0.30, blue: 0.24)
                    : Color(white: 0.16)))
        }
        .buttonStyle(.plain)
    }

    // MARK: 결과

    private func resultSubtitle(_ result: RaceResult) -> String {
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
        switch result {
        case .win:  return "🏆"
        case .lose: return "💥"
        case .draw: return "🤝"
        }
    }

    private func resultTitle(_ result: RaceResult) -> String {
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
                    .foregroundColor(.white)
                Text(resultSubtitle(result))
                    .font(.system(size: 14))
                    .foregroundColor(Color(white: 0.6))
                    .multilineTextAlignment(.center)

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
                .padding(.top, 6)

                Button("나가기", action: onClose)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Color(white: 0.6))
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20).fill(Color(white: 0.15))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(white: 0.28), lineWidth: 1))
            )
            .padding(36)
        }
    }
}
