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
    @State private var boardZoomed = false    // 확대 모드: 보드를 키우고 드래그로 이동
    @State private var probing = false        // 자동깃발 발동 대기: 다음에 탭한 숫자칸 주변 지뢰에 깃발을 꽂는다
    @State private var drawerOpen = false     // 고급+ 아이템 엣지 서랍 열림 여부
    @State private var drawerOffsetY: CGFloat = 0       // 엣지 손잡이 세로 위치(드래그로 이동, 0=가운데)
    @GestureState private var drawerDrag: CGFloat = 0   // 드래그 중 실시간 이동량
    @State private var showLossPopup = false // 패배 시 재시도 팝업
    @State private var showWinPopup = false  // 클리어 시 결과 팝업
    @State private var winCelebrate = false   // 클리어 팝업 등장 축하 애니메이션 트리거
    @State private var winRank: Int? = nil    // 클리어 시 전체 등수 (로딩 중·오프라인이면 nil)
    @State private var rankLoading = false    // 등수 조회 중
    @State private var showCodeSheet = false // 판 코드(시드) 시트
    @State private var pendingResume: SoloSnapshot? = nil  // 이어하기 제안 대기(앱 종료 후 복원)
    @State private var coinToast: String? = nil   // 황금지뢰 발견 등 코인 획득 시 잠깐 뜨는 안내
    @State private var converterActive = false    // 변환기 발동 후 3초간 활성(도크 강조용)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var verticalSizeClass   // 가로면 .compact

    /// 같은 판 재시작 — 재시작 시 깃발 모드는 항상 꺼진 상태로 시작한다.
    private func restartGame() {
        flagMode = false
        game.resetCurrentGame()
    }

    /// 새 판 생성 — 새 게임도 깃발 모드를 끈 상태로 시작한다.
    private func startNewBoard() {
        flagMode = false
        game.newGame()
    }

    /// 상단에 뜨는 코인 획득 안내 캡슐.
    private func coinToastView(_ msg: String) -> some View {
        Text(msg)
            .font(.system(size: 14, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 18).padding(.vertical, 11)
            .background(Capsule().fill(Color.black.opacity(0.82)))
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
    }

    private let contentMaxWidth: CGFloat = 460
    private let appBackground = Theme.bg
    private let accentBlue = Color(red: 0.20, green: 0.45, blue: 0.85)
    private let itemAccent = Color(red: 0.58, green: 0.42, blue: 0.96)   // 자동깃발(아이템) 보라
    private let converterAccent = Color(red: 0.20, green: 0.72, blue: 0.55)   // 변환기(아이템) 에메랄드

    /// 고급·최고급은 칸이 많아 화면이 빽빽하므로, 아이템을 엣지 탭(서랍)에 숨긴다.
    /// 초급·중급은 여유가 있어 하단에 떠 있는 버튼으로 둔다.
    private var itemUsesEdgeDrawer: Bool {
        game.difficulty == .expert || game.difficulty == .ultimate
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(appBackground.ignoresSafeArea())
            // 자동깃발: 초급·중급은 하단 플로팅, 고급+는 오른쪽 엣지 서랍. (팝업 위로 겹치지 않게 팝업 전에 둔다)
            .overlay(alignment: .bottomTrailing) {
                if !itemUsesEdgeDrawer && !anyPopupShowing { bottomFloatingItem }
            }
            // 엣지 서랍은 세로 정중앙이 아니라 바닥에서 살짝 위에 둔다(엄지로 닿기 좋게).
            .overlay(alignment: .bottomTrailing) {
                if itemUsesEdgeDrawer && !anyPopupShowing {
                    edgeDrawer.padding(.bottom, isCompactLayout ? 40 : 96)
                }
            }
            // 변환기 발동 카운트다운 배너 — 보드 위에 잠깐 떴다 사라진다(입력은 통과).
            .overlay {
                ConverterCountdownBanner(active: converterActive)
            }
            .overlay {
                if showLossPopup { lossPopup }
                if showWinPopup { winPopup }
                if pendingResume != nil { resumePopup }
            }
            // 황금지뢰 발견 등 코인 획득 안내 — 상단에 잠깐 떴다 사라진다.
            .overlay(alignment: .top) {
                if let coinToast { coinToastView(coinToast) }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: coinToast)
            .sheet(isPresented: $showCodeSheet) {
                BoardCodeSheet(
                    code: game.boardCode,
                    accent: accentBlue,
                    onNewBoard: { startNewBoard() },
                    onLoad: { game.loadCode($0) }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
            .onChange(of: game.state) { _, newValue in
                if newValue != .playing { probing = false; converterActive = false }   // 게임이 끝/리셋되면 아이템 발동 해제
                withAnimation(.easeInOut(duration: 0.25)) {
                    showLossPopup = (newValue == .lost)
                }
                switch newValue {
                case .won:  Haptics.notify(.success); SoloResumeStore.clear()
                case .lost: Haptics.notify(.error);   SoloResumeStore.clear()
                default:    break
                }
            }
            .onChange(of: game.soloWinResult) { _, result in
                // 기록되는 솔로 클리어에서만 채워진다 → 결과 팝업 + 등수 조회.
                guard let result else { return }
                winRank = nil
                rankLoading = true
                withAnimation(.easeInOut(duration: 0.25)) { showWinPopup = true }
                Task {
                    let rank = await RankingStore.shared.onlineRank(result.difficulty)
                    winRank = rank
                    rankLoading = false
                }
            }
            .onChange(of: game.difficulty) { _, newDiff in
                // 코드 불러오기로 난이도가 바뀌면 방향도 맞춘다 (최고급=세로 기본 + 가로 허용).
                setAppOrientation(newDiff.prefersLandscape ? bigBoardOrientations : .portrait)
            }
            .onChange(of: scenePhase) { _, phase in
                // 백그라운드로 갈 때 진행 중 솔로 판을 저장 → 앱을 완전히 꺼도 복원 가능.
                // (강제 종료도 그 직전에 백그라운드 전환을 거치므로 함께 커버된다)
                if phase == .background, let snap = game.makeResumeSnapshot() {
                    SoloResumeStore.save(snap)
                }
            }
            .onAppear {
                guard !didStart else { return }
                didStart = true
                game.onSoloWin = { [weak game] diff, time in
                    let isBest = RankingStore.shared.recordSolo(difficulty: diff, timeSec: time)
                    RankingStore.shared.awardClearReward(diff)   // 솔로 클리어 코인 보상
                    game?.soloWinResult = .init(difficulty: diff, timeSec: time, isBest: isBest)
                }
                // 황금지뢰를 깃발로 발견하면 코인을 지급하고 상단에 잠깐 안내한다.
                // self/ game을 잡지 않으려고 토스트 바인딩만 캡처한다(StateObject 순환 방지).
                game.onGoldenMineFound = { [coinToast = $coinToast] in
                    RankingStore.shared.awardGoldenMine()
                    Haptics.notify(.success)
                    let msg = "💰 황금지뢰 발견! +\(RankingStore.goldenMineReward) 코인"
                    coinToast.wrappedValue = msg
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        if coinToast.wrappedValue == msg { coinToast.wrappedValue = nil }
                    }
                }
                // 자동깃발: 보유 인벤토리에서 채우고, 쓸 때마다 인벤토리에서 영구 차감한다.
                game.autoFlagSupplier = { RankingStore.shared.ownedFlags }
                game.onConsumeAutoFlag = { _ = RankingStore.shared.consumeFlag() }
                // 변환기: 보유 인벤토리에서 채우고, 발동할 때마다 인벤토리에서 영구 차감한다.
                game.converterSupplier = { RankingStore.shared.ownedConverters }
                game.onConsumeConverter = { _ = RankingStore.shared.consumeConverter() }
                // 저장된 진행 판이 있으면 자동 시작하지 않고 이어/새로 선택을 받는다.
                if let snap = SoloResumeStore.load() {
                    pendingResume = snap
                } else {
                    game.startSolo(difficulty: initialDifficulty)
                }
            }
    }

    // MARK: 레이아웃 분기 (실제 화면이 가로일 때 → 얇은 헤더바 + 꽉 찬 판)

    /// 화면이 실제로 가로(세로 공간이 좁은 compact)일 때만 컨트롤을 한 줄로 합치고 판을 키운다.
    /// 최고급을 세로로 둘 때는 일반(세로) 레이아웃을 쓴다.
    private var isCompactLayout: Bool { verticalSizeClass == .compact }

    @ViewBuilder
    private var content: some View {
        if isCompactLayout {
            compactLayout
        } else {
            standardLayout
        }
    }

    /// 고급(30×16)은 칸이 많아 화면을 꽉 채워야 한다 → 헤더·여백을 줄인 빽빽한 모드.
    private var isDenseLayout: Bool { game.difficulty == .expert }

    /// 일반(세로) 레이아웃 — 상단 바 / 헤더 / 보드 / 안내문구
    private var standardLayout: some View {
        VStack(spacing: isDenseLayout ? 6 : 12) {
            topBar
            header
            boardArea
            statusText
        }
        .padding(.horizontal, isDenseLayout ? 4 : 8)
        .padding(.top, isDenseLayout ? 4 : 10)
        .padding(.bottom, isDenseLayout ? 6 : 14)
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
                .foregroundColor(Theme.textSecondary)
                .padding(.vertical, 6)
                .padding(.horizontal, 11)
                .background(RoundedRectangle(cornerRadius: 9).fill(Theme.fill))
            }
            .buttonStyle(.plain)
            Spacer()
            Text(game.difficulty.rawValue)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(Theme.textSecondary)
            Spacer()
            Button {
                Haptics.tap()
                showCodeSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 38, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Theme.fill))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("판 코드")
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 홈(시작 화면)으로 — 세로 방향으로 되돌린 뒤 돌아간다.
    /// 홈으로 나가면 진행 중 판은 버린다(이어하기는 "앱 종료 후 복원"용이지 홈 이탈 복원이 아니다).
    private func goHome() {
        Haptics.tap()
        SoloResumeStore.clear()
        setAppOrientation(.portrait)
        onHome()
    }

    // MARK: 상단 패널 (지뢰 카운터 / 리셋 / 타이머)

    private var header: some View {
        let dense = isDenseLayout
        return HStack(spacing: 0) {
            counter(game.minesRemaining, dense: dense)
            Spacer(minLength: 8)
            HStack(spacing: dense ? 8 : 12) {
                faceButton(dense: dense)
                zoomToggleButton(dense: dense)
                flagToggleButton(dense: dense)
            }
            Spacer(minLength: 8)
            counter(game.elapsed, dense: dense)
        }
        .frame(maxWidth: contentMaxWidth)
    }

    /// 새 게임(표정) 버튼 — 같은 판(같은 시드)으로 다시 도전
    private func faceButton(dense: Bool = false) -> some View {
        Button {
            Haptics.tap()
            restartGame()
        } label: {
            Text(face)
                .font(.system(size: dense ? 22 : 30))
                .frame(width: dense ? 44 : 56, height: dense ? 36 : 50)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Theme.fillElevated)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))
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

    private func counter(_ value: Int, dense: Bool = false) -> some View {
        Text(String(format: "%03d", min(999, max(-99, value))))
            .font(.system(size: dense ? 18 : 26, weight: .bold, design: .monospaced))
            .foregroundColor(Color(red: 1.0, green: 0.23, blue: 0.19))
            .padding(.horizontal, dense ? 8 : 12)
            .padding(.vertical, dense ? 4 : 6)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.fillElevated, lineWidth: 1))
    }

    // MARK: 얇은 헤더바 (최고급·가로 전용) — 홈·지뢰·얼굴·깃발·타이머·메뉴를 한 줄로

    private var compactBar: some View {
        HStack(spacing: 7) {
            Button(action: goHome) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
            }
            .buttonStyle(.plain)

            compactCounter(game.minesRemaining)

            Spacer(minLength: 6)

            // 얼굴(같은 판 재시작)
            Button {
                Haptics.tap()
                restartGame()
            } label: {
                Text(face)
                    .font(.system(size: 20))
                    .frame(width: 42, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fillElevated)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border)))
            }
            .buttonStyle(.plain)

            // 깃발 모드 토글
            Button {
                Haptics.tap()
                flagMode.toggle()
            } label: {
                Image(systemName: "flag.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(flagMode ? .white : Theme.textSecondary)
                    .frame(width: 40, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24)
                        : Theme.fillElevated))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(flagMode
                        ? Color(red: 1.0, green: 0.55, blue: 0.45)
                        : Theme.border, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(flagMode ? "깃발 모드 켜짐" : "깃발 모드 꺼짐")
            .animation(.easeInOut(duration: 0.15), value: flagMode)

            // 확대 토글
            Button {
                Haptics.tap()
                boardZoomed.toggle()
            } label: {
                Image(systemName: boardZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(boardZoomed ? .white : Theme.textSecondary)
                    .frame(width: 40, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(boardZoomed
                        ? Color(red: 0.20, green: 0.45, blue: 0.85)
                        : Theme.fillElevated))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(boardZoomed
                        ? Color(red: 0.45, green: 0.65, blue: 1.0)
                        : Theme.border, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(boardZoomed ? "확대 끄기" : "확대 보기")
            .animation(.easeInOut(duration: 0.15), value: boardZoomed)

            Spacer(minLength: 6)

            compactCounter(game.elapsed)

            Button {
                Haptics.tap()
                showCodeSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 34, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.fill))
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
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.fillElevated, lineWidth: 1))
    }

    // MARK: 보드

    private var boardArea: some View {
        BoardView(game: game, flagMode: flagMode, zoomedIn: $boardZoomed,
                  probeMode: probing, onProbe: handleProbe)
    }

    // MARK: 자동깃발(아이템)

    /// 발동 중 숫자칸을 탭하면 호출 — 주변 지뢰 자동 깃발을 시도하고 발동을 끈다.
    private func handleProbe(_ r: Int, _ c: Int) {
        let used = game.useAutoFlag(r, c)
        probing = false
        if used { Haptics.notify(.success) } else { Haptics.tap() }
    }

    /// 아이템 버튼/손잡이 탭 — 티켓이 있으면 발동 대기(probing)를 켠다. 서랍은 그대로 열어 둬 연속 사용이 쉽다. 다시 누르면 취소.
    private func toggleProbing() {
        Haptics.tap()
        if probing { probing = false; return }
        guard game.autoFlagTickets > 0, game.state == .playing else { return }
        probing = true
    }

    /// 변환기 발동 — 3초간 활성화하고 도크를 강조한다. 활성 중이거나 보유가 없으면 무시.
    private func fireConverter() {
        Haptics.tap()
        guard !converterActive, game.useConverter() else { return }
        probing = false   // 자동깃발 발동 대기와 겹치지 않게 끈다
        drawerOpen = false   // 발동하면 서랍을 닫고 카운트다운 배너로 안내한다
        Haptics.notify(.success)
        converterActive = true
        DispatchQueue.main.asyncAfter(deadline: .now() + GameModel.converterDuration) {
            converterActive = false
        }
    }

    /// 어떤 팝업이 떠 있으면 아이템 컨트롤은 숨긴다(팝업과 겹치지 않게).
    private var anyPopupShowing: Bool {
        showLossPopup || showWinPopup || pendingResume != nil
    }

    /// 아이템 버튼(공유 비주얼) — 깃발 아이콘 + 남은 개수. 발동 중엔 강조 표시.
    @ViewBuilder
    private func itemButton(dense: Bool) -> some View {
        let disabled = game.autoFlagTickets <= 0 || game.state != .playing
        Button {
            toggleProbing()
        } label: {
            HStack(spacing: dense ? 6 : 8) {
                Image(systemName: "flag.fill")
                    .font(.system(size: dense ? 16 : 18, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("자동깃발")
                        .font(.system(size: dense ? 11 : 13, weight: .bold))
                    Text(probing ? "숫자칸 선택"
                                 : (game.autoFlagTickets > 0 ? "남은 \(game.autoFlagTickets)개" : "상점에서 충전"))
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .foregroundColor(probing ? .white : (disabled ? Theme.textTertiary : Theme.text))
            .padding(.horizontal, dense ? 12 : 16)
            .padding(.vertical, dense ? 8 : 11)
            .background(
                Capsule()
                    .fill(probing ? itemAccent : Theme.fill)
                    .overlay(Capsule().stroke(
                        probing ? Color.white.opacity(0.85)
                                : itemAccent.opacity(disabled ? 0.0 : 0.55),
                        lineWidth: probing ? 2 : 1.5))
            )
            .shadow(color: probing ? itemAccent.opacity(0.6) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .disabled(disabled && !probing)
        .animation(.easeInOut(duration: 0.15), value: probing)
        .animation(.easeInOut(duration: 0.15), value: game.autoFlagTickets)
    }

    /// 변환기 버튼 — 누르면 즉시 3초간 변환을 켠다(활성 중엔 강조 + 재발동 무시).
    @ViewBuilder
    private func converterButton(dense: Bool) -> some View {
        let disabled = game.converterTickets <= 0 || game.state != .playing
        Button {
            fireConverter()
        } label: {
            HStack(spacing: dense ? 6 : 8) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: dense ? 16 : 18, weight: .bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("변환기")
                        .font(.system(size: dense ? 11 : 13, weight: .bold))
                    Text(game.converterTickets > 0 ? "남은 \(game.converterTickets)개" : "상점에서 충전")
                        .font(.system(size: dense ? 9 : 11, weight: .medium))
                        .opacity(0.85)
                }
            }
            .foregroundColor(converterActive ? .white : (disabled ? Theme.textTertiary : Theme.text))
            .padding(.horizontal, dense ? 12 : 16)
            .padding(.vertical, dense ? 8 : 11)
            .background(
                Capsule()
                    .fill(converterActive ? converterAccent : Theme.fill)
                    .overlay(Capsule().stroke(
                        converterActive ? Color.white.opacity(0.85)
                                        : converterAccent.opacity(disabled ? 0.0 : 0.55),
                        lineWidth: converterActive ? 2 : 1.5))
            )
            .shadow(color: converterActive ? converterAccent.opacity(0.6) : .clear, radius: 8)
        }
        .buttonStyle(.plain)
        .disabled(disabled && !converterActive)
        .animation(.easeInOut(duration: 0.15), value: converterActive)
        .animation(.easeInOut(duration: 0.15), value: game.converterTickets)
    }

    /// 초급·중급: 화면 우측 하단에 떠 있는 아이템 버튼 (가운데 안내문구와 겹치지 않게 코너에 둔다)
    private var bottomFloatingItem: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if game.converterTickets > 0 || converterActive {
                converterButton(dense: false)
            }
            itemButton(dense: false)
        }
        .padding(.trailing, 14)
        .padding(.bottom, 52)
    }

    /// 고급·최고급: 오른쪽 가장자리 탭(서랍). 탭을 누르면 아이템이 슬라이드로 나오고, 아이템을 눌러 발동한다.
    private var edgeDrawer: some View {
        HStack(spacing: 0) {
            if drawerOpen {
                VStack(alignment: .trailing, spacing: 6) {
                    itemButton(dense: true)
                    if game.converterTickets > 0 || converterActive {
                        converterButton(dense: true)
                    }
                }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Theme.surface)
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1))
                            .shadow(color: .black.opacity(0.25), radius: 8, x: -2, y: 2)
                    )
                    .padding(.trailing, 2)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            // 가장자리 손잡이 — 발동 중이면 취소, 아니면 서랍 열고닫기
            Button {
                Haptics.tap()
                if probing { probing = false } else { drawerOpen.toggle() }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: drawerHandleIcon)
                        .font(.system(size: 12, weight: .black))
                    if !probing && game.autoFlagTickets > 0 {
                        Text("\(game.autoFlagTickets)")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                    }
                }
                .foregroundColor(.white)
                .frame(width: 18, height: 84)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12)
                        .fill(probing ? itemAccent : itemAccent.opacity(0.9))
                        .shadow(color: .black.opacity(0.35), radius: 4, x: -2, y: 0)
                )
            }
            .buttonStyle(.plain)
        }
        .offset(y: drawerOffsetY + drawerDrag)
        // 손잡이를 위아래로 드래그해 위치 이동 (탭은 그대로 열고닫기로 동작)
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .updating($drawerDrag) { value, state, _ in
                    state = value.translation.height
                }
                .onEnded { value in
                    let limit = UIScreen.main.bounds.height / 2 - 110
                    drawerOffsetY = min(max(drawerOffsetY + value.translation.height, -limit), limit)
                }
        )
        .animation(.easeInOut(duration: 0.2), value: drawerOpen)
        .animation(.easeInOut(duration: 0.15), value: probing)
    }

    private var drawerHandleIcon: String {
        if probing { return "xmark" }                       // 발동 중 → 취소
        return drawerOpen ? "chevron.right" : "chevron.left"
    }

    /// 확대 버튼 — 켜면 보드를 키워서 보고, 드래그로 이동할 수 있다. (이모지 옆에 위치)
    private func zoomToggleButton(dense: Bool = false) -> some View {
        Button {
            Haptics.tap()
            boardZoomed.toggle()
        } label: {
            Image(systemName: boardZoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                .font(.system(size: dense ? 16 : 20, weight: .bold))
                .foregroundColor(boardZoomed ? .white : Theme.textSecondary)
                .frame(width: dense ? 44 : 50, height: dense ? 36 : 50)
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(boardZoomed
                        ? Color(red: 0.20, green: 0.45, blue: 0.85)
                        : Theme.fillElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(boardZoomed
                        ? Color(red: 0.45, green: 0.65, blue: 1.0)
                        : Theme.border,
                        lineWidth: 1.5)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(boardZoomed ? "확대 끄기" : "확대 보기")
        .animation(.easeInOut(duration: 0.15), value: boardZoomed)
    }

    /// 깃발 모드 전환 버튼 (켜면 탭=깃발 / 길게=칸 열기). 헤더의 얼굴 버튼 옆에 위치.
    private func flagToggleButton(dense: Bool = false) -> some View {
        Button {
            Haptics.tap()
            flagMode.toggle()
        } label: {
            Image(systemName: "flag.fill")
                .font(.system(size: dense ? 16 : 22, weight: .bold))
                .foregroundColor(flagMode ? .white : Theme.textSecondary)
                .frame(width: dense ? 44 : 50, height: dense ? 36 : 50)
                .background(
                    RoundedRectangle(cornerRadius: 10).fill(flagMode
                        ? Color(red: 0.90, green: 0.30, blue: 0.24)
                        : Theme.fillElevated)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10).stroke(flagMode
                        ? Color(red: 1.0, green: 0.55, blue: 0.45)
                        : Theme.border,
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
                if probing {
                    Text("🚩 자동깃발 · 숫자칸을 선택하면 주변 지뢰에 깃발을 꽂아요")
                } else if flagMode {
                    Text("🚩 깃발 모드 · 탭: 깃발 꽂기 · 길게 누르기: 칸 열기")
                } else {
                    Text("탭: 칸 열기 · 길게 누르기: 깃발 · 숫자 탭: 주변 일괄 열기")
                }
            }
        }
        .font(.system(size: isDenseLayout ? 11 : 13, weight: .medium))
        .foregroundColor(Theme.textSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: contentMaxWidth)
    }

    // MARK: 이어하기 팝업 (앱 종료 후 복원)

    /// 저장된 진행 판으로 그대로 이어서 시작한다.
    private func resumeSaved() {
        guard let snap = pendingResume else { return }
        flagMode = false
        game.restore(from: snap)
        setAppOrientation(game.difficulty.prefersLandscape ? bigBoardOrientations : .portrait)
        SoloResumeStore.clear()   // 복원으로 소비 — 다음 백그라운드에서 다시 저장된다
        pendingResume = nil
    }

    /// 저장된 판을 버리고 (이번에 고른 난이도로) 새 판을 시작한다.
    private func discardSavedAndStartNew() {
        SoloResumeStore.clear()
        pendingResume = nil
        game.startSolo(difficulty: initialDifficulty)
    }

    private var resumePopup: some View {
        let diffName = pendingResume.flatMap { Difficulty(rawValue: $0.difficulty)?.rawValue } ?? ""
        let secs = pendingResume?.elapsed ?? 0
        let accentGreen = Color(red: 0.20, green: 0.55, blue: 0.40)
        return ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()

            VStack(spacing: 14) {
                Text("⏸️").font(.system(size: 50))
                Text("이어서 할까요?")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("\(diffName) · \(secs)초까지 진행한 판이 있어요.")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                Button {
                    Haptics.tap()
                    resumeSaved()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.uturn.backward")
                        Text("이어서 하기")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12).fill(accentGreen))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button {
                    Haptics.tap()
                    discardSavedAndStartNew()
                } label: {
                    Text("새로 하기")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fillElevated))
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.fillElevated, lineWidth: 1))
            )
            .padding(36)
        }
        .transition(.opacity)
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
                    .foregroundColor(Theme.text)
                Text(game.canContinue
                     ? "이어서 계속하거나, 새로운 판으로 다시 시작할 수 있어요."
                     : "새로운 판으로 다시 시작할까요?")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)

                // 이어하기 — 밟은 지뢰는 깃발로 표시되고 그대로 이어서 진행한다.
                if game.canContinue {
                    Button {
                        Haptics.tap()
                        withAnimation(.easeInOut(duration: 0.2)) { showLossPopup = false }
                        game.continueGame()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.uturn.backward")
                            Text("이어하기")
                        }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(red: 0.20, green: 0.55, blue: 0.40))
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)

                    Text("이어한 판은 최고기록·랭킹에 기록되지 않아요.")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.textTertiary)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Haptics.tap()
                    startNewBoard()
                } label: {
                    Text("새 판으로 다시")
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
                .padding(.top, game.canContinue ? 0 : 6)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showLossPopup = false }
                } label: {
                    Text("보드 보기")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.fillElevated, lineWidth: 1))
            )
            .padding(36)
        }
        .transition(.opacity)
    }

    // MARK: 클리어 팝업 (기록 + 등수 + 다시하기/홈)

    private var winPopup: some View {
        let result = game.soloWinResult
        let accentGreen = Color(red: 0.20, green: 0.55, blue: 0.40)
        let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
        return ZStack {
            Color.black.opacity(0.6)
                .ignoresSafeArea()

            // 색종이 축하 효과 — 카드 뒤에서 쏟아진다
            ConfettiView()

            VStack(spacing: 12) {
                // 이모지는 카드보다 살짝 늦게 통통 튀어 오른다
                Text("🎉")
                    .font(.system(size: 54))
                    .scaleEffect(winCelebrate ? 1 : 0.2)
                    .rotationEffect(.degrees(winCelebrate ? 0 : -30))
                    .animation(.spring(response: 0.55, dampingFraction: 0.5).delay(0.12),
                               value: winCelebrate)
                Text("클리어!")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)

                // 이번 기록 시간
                Text(winTimeLabel(result?.timeSec ?? game.elapsed))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)

                // 신기록 여부
                if result?.isBest == true {
                    Text("🏆 최고 기록 경신!")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(gold))
                        .scaleEffect(winCelebrate ? 1.0 : 0.9)
                        .shadow(color: gold.opacity(winCelebrate ? 0.7 : 0.0), radius: 10)
                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                                   value: winCelebrate)
                } else if let d = result?.difficulty, let best = RankingStore.shared.bestLocal(d) {
                    Text("내 최고 \(winTimeLabel(best))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                }

                // 전체 등수
                Group {
                    if rankLoading {
                        HStack(spacing: 7) {
                            ProgressView().tint(gold).scaleEffect(0.8)
                            Text("등수 집계 중…")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.textSecondary)
                        }
                    } else if let rank = winRank {
                        Text("🏅 전체 \(rank)등")
                            .font(.system(size: 18, weight: .heavy, design: .rounded))
                            .foregroundColor(gold)
                    } else {
                        Text("전체 등수는 온라인 연결 시 표시돼요")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(height: 30)
                .padding(.top, 2)

                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) { showWinPopup = false }
                    startNewBoard()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("한 번 더")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12).fill(accentGreen))
                }
                .buttonStyle(.plain)
                .padding(.top, 6)

                Button {
                    Haptics.tap()
                    showWinPopup = false
                    onHome()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "house.fill")
                        Text("홈으로")
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(Theme.text)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fillElevated))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { showWinPopup = false }
                } label: {
                    Text("결과 보기")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(26)
            .frame(maxWidth: 300)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Theme.fill)
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(gold.opacity(0.5), lineWidth: 1.5))
                    .shadow(color: gold.opacity(0.35), radius: 26)   // 금빛 글로우로 특별한 느낌
            )
            // 카드가 통통 튀며 등장 (스프링 오버슈트)
            .scaleEffect(winCelebrate ? 1 : 0.7)
            .opacity(winCelebrate ? 1 : 0)
            .animation(.spring(response: 0.45, dampingFraction: 0.68), value: winCelebrate)
            .padding(36)
        }
        .onAppear {
            winCelebrate = false
            // 다음 런루프에서 켜야 0.7→1 스프링이 확실히 재생된다
            DispatchQueue.main.async { winCelebrate = true }
        }
        .onDisappear { winCelebrate = false }
        .transition(.opacity)
    }

    /// 60초 미만은 "X초", 그 이상은 "M:SS".
    private func winTimeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}

// MARK: - 축하 색종이 효과

/// 클리어 팝업 뒤에서 화면 위로 쏟아지는 색종이 애니메이션.
/// 등장할 때마다 무작위 색·크기·낙하 속도·회전으로 새로 뿌려진다. (입력은 통과시킨다)
private struct ConfettiView: View {
    /// 색종이 한 조각의 무작위 속성
    private struct Piece: Identifiable {
        let id: Int
        let x: CGFloat        // 시작 가로 위치 (0…1, 화면 너비 비율)
        let color: Color
        let size: CGFloat
        let delay: Double
        let duration: Double
        let spin: Double      // 떨어지며 도는 각도
        let drift: CGFloat    // 좌우로 흩날리는 양
        let isRect: Bool      // 사각/원 조각 섞기
    }

    @State private var falling = false
    private let pieces: [Piece]

    private static let palette: [Color] = [
        Color(red: 0.95, green: 0.30, blue: 0.40),   // 빨강
        Color(red: 0.98, green: 0.78, blue: 0.30),   // 금색
        Color(red: 0.30, green: 0.75, blue: 0.55),   // 초록
        Color(red: 0.30, green: 0.55, blue: 0.95),   // 파랑
        Color(red: 0.70, green: 0.45, blue: 0.95),   // 보라
        Color(red: 0.98, green: 0.55, blue: 0.75),   // 분홍
    ]

    init(count: Int = 70) {
        pieces = (0..<count).map { i in
            Piece(
                id: i,
                x: CGFloat.random(in: 0...1),
                color: Self.palette.randomElement()!,
                size: CGFloat.random(in: 7...13),
                delay: Double.random(in: 0...1.4),
                duration: Double.random(in: 2.2...3.8),
                spin: Double.random(in: 240...900) * (Bool.random() ? 1 : -1),
                drift: CGFloat.random(in: -45...45),
                isRect: Bool.random()
            )
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(pieces) { p in
                    shape(p)
                        .position(
                            x: p.x * geo.size.width + (falling ? p.drift : 0),
                            y: falling ? geo.size.height + 50 : -50
                        )
                        .rotationEffect(.degrees(falling ? p.spin : 0))
                        .animation(
                            .easeIn(duration: p.duration)
                                .delay(p.delay)
                                .repeatForever(autoreverses: false),
                            value: falling
                        )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear { falling = true }
    }

    @ViewBuilder
    private func shape(_ p: Piece) -> some View {
        if p.isRect {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(p.color)
                .frame(width: p.size, height: p.size * 0.45)
        } else {
            Circle()
                .fill(p.color)
                .frame(width: p.size * 0.8, height: p.size * 0.8)
        }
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

    private let sheetBackground = Theme.surface

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("판 코드")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(Theme.text)
                Text("코드를 공유하면 상대도 같은 판을 풀 수 있어요")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 20)

            // 현재 판 코드 + 복사 / 새 판
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("이 판")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                    Text(code ?? "—")
                        .font(.system(size: 22, weight: .bold, design: .monospaced))
                        .foregroundColor(Theme.text)
                        .textSelection(.enabled)
                }
                Spacer()
                Button { copyCode() } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 44, height: 38)
                        .background(RoundedRectangle(cornerRadius: 9)
                            .fill(copied ? Color(red: 0.20, green: 0.65, blue: 0.35) : Theme.fillElevated))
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
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.fill))

            // 코드 입력 → 같은 판 불러오기
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    TextField("", text: $input,
                              prompt: Text("코드 입력 (예: I-3F8A2C)").foregroundColor(Theme.textTertiary))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .font(.system(size: 15, design: .monospaced))
                        .foregroundColor(Theme.text)
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.bg))
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(loadError ? Color(red: 1.0, green: 0.45, blue: 0.45) : Theme.fillElevated, lineWidth: 1))
                        .onSubmit { load() }
                    Button("불러오기", action: load)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.text)
                        .frame(width: 78, height: 44)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.fillElevated))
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
}
