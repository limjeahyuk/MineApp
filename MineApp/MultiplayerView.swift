import SwiftUI

/// 멀티플레이(레이스) 전체 화면: 상대 검색 → 레이스 → 결과
struct MultiplayerView: View {
    @StateObject private var vm: RaceViewModel
    @State private var flagMode = false
    let difficulty: Difficulty
    let onClose: () -> Void

    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let meColor = Color(red: 0.20, green: 0.55, blue: 0.95)
    private let oppColor = Color(red: 0.95, green: 0.45, blue: 0.30)

    init(difficulty: Difficulty, onClose: @escaping () -> Void) {
        self.difficulty = difficulty
        self.onClose = onClose
        _vm = StateObject(wrappedValue: RaceViewModel(service: Self.makeService()))
    }

    /// Firebase SDK가 추가되면 실제 온라인 매칭, 없으면 오프라인 목 상대.
    private static func makeService() -> MatchService {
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
        .onAppear { vm.start(difficulty: difficulty) }
        .onDisappear { vm.leave() }
    }

    // MARK: 상대 검색 중

    private var searchingView: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView().scaleEffect(1.6).tint(.white)
            Text("상대를 찾는 중…")
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.white)
            Text("같은 보드로 동시에 겨루는 레이스")
                .font(.system(size: 13))
                .foregroundColor(Color(white: 0.55))
            Spacer()
            Button("취소", action: onClose)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(Color(white: 0.6))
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
            progressRow(label: "나", value: vm.myProgress, color: meColor)
            progressRow(label: vm.match?.opponentName ?? "상대", value: vm.opponent.progress, color: oppColor)
        }
    }

    private func progressRow(label: String, value: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Color(white: 0.7))
                .lineLimit(1)
                .frame(width: 70, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.18))
                    Capsule().fill(color)
                        .frame(width: max(0, min(1, value)) * geo.size.width)
                }
            }
            .frame(height: 10)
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

    private func resultOverlay(_ result: RaceResult) -> some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 12) {
                Text(result == .win ? "🏆" : "💥").font(.system(size: 54))
                Text(result == .win ? "승리!" : "패배")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                Text(result == .win ? "상대보다 먼저 클리어했어요" : "상대가 먼저 끝냈어요")
                    .font(.system(size: 14))
                    .foregroundColor(Color(white: 0.6))

                Button {
                    vm.rematch(difficulty: difficulty)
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
