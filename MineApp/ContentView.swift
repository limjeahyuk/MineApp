import SwiftUI
import UIKit

struct ContentView: View {
    /// 시작 화면에서 고른 난이도 (프리뷰·직접 호출 시 기본값)
    var initialDifficulty: Difficulty = .beginner
    /// 시작 화면(홈)으로 돌아가기
    var onHome: () -> Void = {}

    @StateObject private var game = GameModel()
    @State private var didStart = false      // 시작 1회만 적용
    @State private var flagMode = false      // 깃발 모드: 탭=깃발, 길게=칸 열기
    @State private var showLossPopup = false // 패배 시 재시도 팝업
    @State private var showCodeSheet = false // 판 코드(시드) 시트

    private let contentMaxWidth: CGFloat = 460
    private let appBackground = Color(red: 0.07, green: 0.08, blue: 0.10)
    private let accentBlue = Color(red: 0.20, green: 0.45, blue: 0.85)

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(appBackground.ignoresSafeArea())
            .overlay {
                if showLossPopup { lossPopup }
            }
            .sheet(isPresented: $showCodeSheet) {
                BoardCodeSheet(
                    code: game.boardCode,
                    accent: accentBlue,
                    onNewBoard: { game.newGame() },
                    onLoad: { game.loadCode($0) }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .onChange(of: game.state) { _, newValue in
                withAnimation(.easeInOut(duration: 0.25)) {
                    showLossPopup = (newValue == .lost)
                }
                switch newValue {
                case .won:  Haptics.notify(.success)
                case .lost: Haptics.notify(.error)
                default:    break
                }
            }
            .onChange(of: game.difficulty) { _, newDiff in
                // 코드 불러오기로 난이도가 바뀌면 방향도 맞춘다 (최고급=가로).
                setAppOrientation(newDiff.prefersLandscape ? .landscapeRight : .portrait)
            }
            .onAppear {
                guard !didStart else { return }
                didStart = true
                game.onSoloWin = { diff, time in
                    RankingStore.shared.recordSolo(difficulty: diff, timeSec: time)
                }
                game.startSolo(difficulty: initialDifficulty)
            }
    }

    // MARK: 레이아웃 분기 (최고급=가로 → 얇은 헤더바 + 꽉 찬 판)

    /// 최고급은 가로 화면이라 세로 공간이 귀하다. 컨트롤을 한 줄로 합치고 판을 키운다.
    private var isCompactLayout: Bool { game.difficulty.prefersLandscape }

    @ViewBuilder
    private var content: some View {
        if isCompactLayout {
            compactLayout
        } else {
            standardLayout
        }
    }

    /// 일반(세로) 레이아웃 — 상단 바 / 헤더 / 보드 / 안내문구
    private var standardLayout: some View {
        VStack(spacing: 12) {
            topBar
            header
            boardArea
            statusText
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    /// 컴팩트(가로·최고급) 레이아웃 — 얇은 헤더바 한 줄 + 화면을 거의 가득 채우는 보드
    private var compactLayout: some View {
        VStack(spacing: 5) {
            compactBar
            boardArea
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
    }

    // MARK: 상단 바 (홈 버튼 + 난이도 + ⋯ 메뉴)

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
            Spacer()
            Button {
                Haptics.tap()
                showCodeSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Color(white: 0.62))
                    .frame(width: 38, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("판 코드")
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 홈(시작 화면)으로 — 세로 방향으로 되돌린 뒤 돌아간다.
    private func goHome() {
        Haptics.tap()
        setAppOrientation(.portrait)
        onHome()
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

    /// 새 게임(표정) 버튼 — 같은 판(같은 시드)으로 다시 도전
    private var faceButton: some View {
        Button {
            Haptics.tap()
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

    // MARK: 얇은 헤더바 (최고급·가로 전용) — 홈·지뢰·얼굴·깃발·타이머·메뉴를 한 줄로

    private var compactBar: some View {
        HStack(spacing: 7) {
            Button(action: goHome) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Color(white: 0.62))
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)

            compactCounter(game.minesRemaining)

            Spacer(minLength: 6)

            // 얼굴(같은 판 재시작)
            Button {
                Haptics.tap()
                game.resetCurrentGame()
            } label: {
                Text(face)
                    .font(.system(size: 20))
                    .frame(width: 42, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.20))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(white: 0.34))))
            }
            .buttonStyle(.plain)

            // 깃발 모드 토글
            Button {
                Haptics.tap()
                flagMode.toggle()
            } label: {
                Image(systemName: "flag.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(flagMode ? .white : Color(white: 0.5))
                    .frame(width: 40, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24)
                        : Color(white: 0.20)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(flagMode
                        ? Color(red: 1.0, green: 0.55, blue: 0.45)
                        : Color(white: 0.34), lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
            .animation(.easeInOut(duration: 0.15), value: flagMode)

            Spacer(minLength: 6)

            compactCounter(game.elapsed)

            Button {
                Haptics.tap()
                showCodeSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Color(white: 0.62))
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.14)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("판 코드")
        }
    }

    /// 얇은 헤더바용 작은 카운터 (지뢰 수 / 경과 초)
    private func compactCounter(_ value: Int) -> some View {
        Text(String(format: "%03d", min(999, max(-99, value))))
            .font(.system(size: 16, weight: .bold, design: .monospaced))
            .foregroundColor(Color(red: 1.0, green: 0.23, blue: 0.19))
            .padding(.horizontal, 7)
            .frame(height: 30)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(white: 0.25), lineWidth: 1))
    }

    // MARK: 보드

    private var boardArea: some View {
        BoardView(game: game, flagMode: flagMode)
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
                if let code = game.boardCode {
                    let best = game.bestTime(forCode: code) ?? game.elapsed
                    Text("🎉 \(game.elapsed)초 클리어!  (이 판 최고 \(best)초)")
                } else {
                    Text("🎉 클리어! 새 게임을 시작하려면 얼굴을 누르세요.")
                }
            case .lost:
                Text("💥 지뢰를 밟았어요. 얼굴을 눌러 다시 도전!")
            default:
                if flagMode {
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
                Text("같은 판을 다시 도전할까요?")
                    .font(.system(size: 14))
                    .foregroundColor(Color(white: 0.6))

                Button {
                    Haptics.tap()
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

/// 판 코드(시드) 시트 — 현재 판 코드를 복사하거나, 코드를 입력해 같은 판을 불러온다.
private struct BoardCodeSheet: View {
    let code: String?
    let accent: Color
    let onNewBoard: () -> Void
    let onLoad: (String) -> Bool

    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var loadError = false
    @State private var copied = false

    private let sheetBackground = Color(red: 0.10, green: 0.11, blue: 0.13)

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("판 코드")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                Text("코드를 공유하면 상대도 같은 판을 풀 수 있어요")
                    .font(.system(size: 12))
                    .foregroundColor(Color(white: 0.55))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 20)

            // 현재 판 코드 + 복사 / 새 판
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("이 판")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color(white: 0.5))
                    Text(code ?? "—")
                        .font(.system(size: 22, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .textSelection(.enabled)
                }
                Spacer()
                Button { copyCode() } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9)
                            .fill(copied ? Color(red: 0.20, green: 0.65, blue: 0.35) : Color(white: 0.24)))
                }
                .buttonStyle(.plain)
                .disabled(code == nil)

                Button {
                    Haptics.tap()
                    onNewBoard()
                    copied = false
                    dismiss()
                } label: {
                    Text("새 판")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 58, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9).fill(accent))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.16)))

            // 코드 입력 → 같은 판 불러오기
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField("", text: $input,
                              prompt: Text("코드 입력 (예: I-3F8A2C)").foregroundColor(Color(white: 0.4)))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .font(.system(size: 15, design: .monospaced))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(loadError ? Color(red: 1.0, green: 0.45, blue: 0.45) : Color(white: 0.28), lineWidth: 1))
                        .onSubmit { load() }
                    Button("불러오기", action: load)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 78, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.24)))
                        .buttonStyle(.plain)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if loadError {
                    Text("코드를 인식할 수 없어요. 예: I-3F8A2C")
                        .font(.system(size: 11))
                        .foregroundColor(Color(red: 1.0, green: 0.45, blue: 0.45))
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sheetBackground.ignoresSafeArea())
        .preferredColorScheme(.dark)
    }

    private func copyCode() {
        guard let code else { return }
        UIPasteboard.general.string = code
        Haptics.tap()
        copied = true
    }

    private func load() {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if onLoad(trimmed) {
            Haptics.tap()
            dismiss()
        } else {
            loadError = true
        }
    }
}

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
