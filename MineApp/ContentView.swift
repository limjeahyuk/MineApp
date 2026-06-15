import SwiftUI
import UIKit

struct ContentView: View {
    /// 시작 화면에서 고른 난이도 (프리뷰·직접 호출 시 기본값)
    var initialDifficulty: Difficulty = .beginner
    /// 시작 화면에서 고른 모드 (혼자 / 판 코드 대전)
    var initialMode: GameMode = .solo
    /// 시작 화면(홈)으로 돌아가기
    var onHome: () -> Void = {}

    @StateObject private var game = GameModel()
    @State private var didStart = false        // 시작 1회만 적용
    @State private var flagMode = false        // 깃발 모드: 탭=깃발, 길게=칸 열기
    @State private var showVersusPanel = true  // 대전 패널: 대기/승리 시 표시, 플레이/패배 시 숨김
    @State private var showLossPopup = false   // 패배 시 재시도 팝업
    @State private var versusCodeInput = ""    // 대전: 코드 입력
    @State private var loadError = false       // 대전: 잘못된 코드 안내
    @State private var countdown: Int? = nil   // 대전: 3·2·1 카운트다운 (nil이면 비활성)

    private let contentMaxWidth: CGFloat = 460
    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let accentBlue = Color(red: 0.20, green: 0.45, blue: 0.85)

    var body: some View {
        VStack(spacing: 12) {
            topBar
            if game.mode == .versus && showVersusPanel {
                versusPanel
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            header
            boardArea
            statusText
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appBackground.ignoresSafeArea())
        .overlay {
            if showLossPopup { lossPopup }
        }
        .onChange(of: game.state) { _, newValue in
            // 대기/승리 시 대전 패널을 펼치고, 시작(playing) 시 접는다.
            // 패배 시에는 재시도 팝업을 띄운다.
            withAnimation(.easeInOut(duration: 0.25)) {
                showVersusPanel = (newValue == .ready || newValue == .won)
                showLossPopup = (newValue == .lost)
            }
            switch newValue {
            case .won:  Haptics.notify(.success)
            case .lost: Haptics.notify(.error)
            default:    break
            }
        }
        .onChange(of: game.difficulty) { _, newDiff in
            // 대전 코드 불러오기로 난이도가 바뀌면 방향도 맞춘다 (최고급=가로).
            setAppOrientation(newDiff.prefersLandscape ? .landscapeRight : .portrait)
        }
        .onAppear {
            guard !didStart else { return }
            didStart = true
            switch initialMode {
            case .solo:   game.startSolo(difficulty: initialDifficulty)
            case .versus: game.startVersus(difficulty: initialDifficulty)
            }
        }
    }

    // MARK: 상단 바 (홈 버튼 + 현재 난이도)

    private var topBar: some View {
        HStack {
            Button(action: goHome) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("홈")
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Color(white: 0.62))
                .padding(.vertical, 6)
                .padding(.horizontal, 11)
                .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)
            Spacer()
            Text(game.difficulty.rawValue)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Color(white: 0.5))
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 홈(시작 화면)으로 — 세로 방향으로 되돌린 뒤 돌아간다.
    private func goHome() {
        Haptics.tap()
        countdown = nil
        setAppOrientation(.portrait)
        onHome()
    }

    // MARK: 대전 패널 (판 코드 공유 / 불러오기)

    private var versusPanel: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("판 코드")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(white: 0.5))
                    Text(game.boardCode ?? "—")
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .textSelection(.enabled)
                }
                Spacer()
                Button { copyCode() } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.24)))
                }
                .buttonStyle(.plain)
                .disabled(game.boardCode == nil)
                Button { game.newRandomVersus() } label: {
                    Text("새 판")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 58, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9).fill(accentBlue))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                TextField("", text: $versusCodeInput, prompt: Text("코드 입력 (예: I-3F8A2C)").foregroundColor(Color(white: 0.4)))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .font(.system(size: 15, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(white: 0.28), lineWidth: 1))
                    .onSubmit { loadCode() }
                Button { loadCode() } label: {
                    Text("불러오기")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 78, height: 40)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.24)))
                }
                .buttonStyle(.plain)
                .disabled(versusCodeInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            if loadError {
                Text("코드를 인식할 수 없어요. 예: I-3F8A2C")
                    .font(.system(size: 11))
                    .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(maxWidth: contentMaxWidth)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.13)))
    }

    private func copyCode() {
        guard let code = game.boardCode else { return }
        UIPasteboard.general.string = code
        Haptics.tap()
    }

    private func loadCode() {
        let trimmed = versusCodeInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let ok = game.loadVersus(code: trimmed)
        loadError = !ok
        if ok { versusCodeInput = "" }
    }

    // MARK: 상단 패널 (지뢰 카운터 / 리셋 / 타이머)

    private var header: some View {
        HStack(spacing: 0) {
            counter(game.minesRemaining)
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                faceButton
                flagToggleButton
            }
            Spacer(minLength: 8)
            counter(game.elapsed)
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 새 게임(표정) 버튼 — 대전 모드면 같은 판 재도전
    private var faceButton: some View {
        Button {
            Haptics.tap()
            countdown = nil
            game.resetCurrentGame()
        } label: {
            Text(face)
                .font(.system(size: 30))
                .frame(width: 56, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(white: 0.20))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(white: 0.34)))
                )
        }
        .buttonStyle(.plain)
    }

    private var face: String {
        switch game.state {
        case .won: return "😎"
        case .lost: return "😵"
        default: return "🙂"
        }
    }

    private func counter(_ value: Int) -> some View {
        Text(String(format: "%03d", min(999, max(-99, value))))
            .font(.system(size: 26, weight: .bold, design: .monospaced))
            .foregroundColor(Color(red: 1.0, green: 0.23, blue: 0.19))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(white: 0.25), lineWidth: 1))
    }

    // MARK: 보드 (싱글·멀티 공용 BoardView)

    private var boardArea: some View {
        ZStack {
            BoardView(game: game, flagMode: flagMode)
                .allowsHitTesting(boardInteractive)
            // 대전: 시작 전 "시작" 버튼
            if game.mode == .versus && game.state == .ready && countdown == nil {
                startOverlay
            }
            // 대전: 3·2·1 카운트다운
            if let n = countdown {
                countdownOverlay(n)
            }
        }
    }

    /// 보드 입력 허용 여부 — 대전은 시작 전(.ready)·카운트다운 중 차단, .playing부터 허용. 혼자는 항상 허용.
    private var boardInteractive: Bool {
        if countdown != nil { return false }
        if game.mode == .versus && game.state == .ready { return false }
        return true
    }

    /// 대전 시작 버튼 (보드 위 오버레이) — 두 사람이 같이 눌러 카운트다운으로 동시 출발
    private var startOverlay: some View {
        ZStack {
            Color.black.opacity(0.35)
            Button { startCountdown() } label: {
                Label("시작", systemImage: "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 44)
                    .frame(height: 60)
                    .background(Capsule().fill(accentBlue))
            }
            .buttonStyle(.plain)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// 3·2·1·GO! 카운트다운 오버레이
    private func countdownOverlay(_ n: Int) -> some View {
        ZStack {
            Color.black.opacity(0.55)
            Text(n > 0 ? "\(n)" : "GO!")
                .font(.system(size: 96, weight: .heavy, design: .rounded))
                .foregroundColor(.white)
                .shadow(color: accentBlue.opacity(0.8), radius: 12)
                .id(n)
                .transition(.scale.combined(with: .opacity))
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    /// 시작 버튼 → 3·2·1·GO! → 타이머 시작(동시 출발)
    private func startCountdown() {
        Haptics.tap()
        withAnimation(.easeInOut(duration: 0.2)) { showVersusPanel = false }
        Task { @MainActor in
            for n in [3, 2, 1] {
                withAnimation(.spring(response: 0.3)) { countdown = n }
                Haptics.tap()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            withAnimation(.spring(response: 0.3)) { countdown = 0 }   // GO!
            Haptics.notify(.success)
            try? await Task.sleep(nanoseconds: 450_000_000)
            countdown = nil
            game.beginVersusPlay()
        }
    }

    /// 깃발 모드 전환 버튼 (켜면 탭=깃발 / 길게=칸 열기). 헤더의 얼굴 버튼 옆에 위치.
    private var flagToggleButton: some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundColor(flagMode ? .white : Color(white: 0.5))
                .frame(width: 50, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24)
                        : Color(white: 0.20))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(flagMode
                        ? Color(red: 1.0, green: 0.55, blue: 0.45)
                        : Color(white: 0.34),
                        lineWidth: 1.5)
                )
                .shadow(color: flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24).opacity(0.5)
                        : .clear,
                        radius: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
        .animation(.easeInOut(duration: 0.15), value: flagMode)
    }

    @ViewBuilder
    private var statusText: some View {
        Group {
            switch game.state {
            case .won:
                if game.mode == .versus, let code = game.boardCode {
                    let best = game.bestTime(forCode: code) ?? game.elapsed
                    Text("🎉 \(game.elapsed)초 클리어!  (이 판 최고 \(best)초)\n같은 코드로 상대와 시간을 겨뤄보세요.")
                } else {
                    Text("🎉 클리어! 새 게임을 시작하려면 얼굴을 누르세요.")
                }
            case .lost:
                Text("💥 지뢰를 밟았어요. 얼굴을 눌러 다시 도전!")
            default:
                if game.mode == .versus {
                    Text("같은 코드 = 같은 판. 둘이 '시작'을 함께 누르면 3·2·1 후 출발해요.")
                } else if flagMode {
                    Text("🚩 깃발 모드 · 탭: 깃발 꽂기 · 길게 누르기: 칸 열기")
                } else {
                    Text("탭: 칸 열기 · 길게 누르기: 깃발 · 숫자 탭: 주변 일괄 열기")
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(Color(white: 0.62))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: contentMaxWidth)
    }

    // MARK: 패배 팝업 (재시도)

    private var lossPopup: some View {
        ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                Text("💥").font(.system(size: 54))
                Text("지뢰를 밟았어요!")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(.white)
                Text(game.mode == .versus ? "같은 판을 다시 도전할까요?" : "다시 도전해 볼까요?")
                    .font(.system(size: 14))
                    .foregroundColor(Color(white: 0.6))

                Button {
                    Haptics.tap()
                    countdown = nil
                    game.resetCurrentGame()
                } label: {
                    Text("다시 도전")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 0.90, green: 0.30, blue: 0.24))
                        )
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showLossPopup = false }
                } label: {
                    Text("보드 보기")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Color(white: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color(white: 0.15))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(white: 0.28), lineWidth: 1))
            )
            .padding(36)
        }
        .transition(.opacity)
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
