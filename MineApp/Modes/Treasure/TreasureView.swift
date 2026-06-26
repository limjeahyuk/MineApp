import SwiftUI

/// 보물찾기(솔로) 화면. 보드 렌더링은 공용 `TreasureBoardView`가 담당하고,
/// 여기선 상단/하단 바·힌트·승리 오버레이 등 솔로 크롬만 둔다.
struct TreasureView: View {
    let onClose: () -> Void

    @StateObject private var game = TreasureModel(size: 51)
    @State private var flagMode = true     // 보물찾기는 깃발 위주 플레이라 기본 ON
    @State private var probing = false     // 자동깃발 아이템 발동 대기
    @State private var converterActive = false   // 변환기 발동 후 3초간 활성(도크 강조용)
    @State private var wiredInventory = false   // 자동깃발 인벤토리 배선 1회만
    @State private var reviewing = false   // 승리창 대신 보드로 클리어 경로를 복기 중

    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 10) {
                topBar
                hint
                TreasureBoardView(game: game, flagMode: flagMode,
                                  probeMode: probing, onProbe: handleProbe, reviewing: reviewing)
                if !reviewing { bottomBar }   // 복기 중엔 하단 바를 숨겨 reviewBar와 겹치지 않게
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            // 자동깃발 아이템 — 보드가 커서 오른쪽 엣지 서랍으로 띄운다.
            if game.state == .playing {
                AutoFlagDock(tickets: game.autoFlagTickets,
                             isPlaying: game.state == .playing,
                             usesEdgeDrawer: true,
                             probing: $probing,
                             drawerBottomPadding: 110,
                             converterTickets: game.converterTickets,
                             onConverter: fireConverter,
                             converterActive: converterActive)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }

            // 변환기 발동 카운트다운 배너 — 보드 위에 잠깐(입력은 통과).
            ConverterCountdownBanner(active: converterActive)

            if game.won && !reviewing { winOverlay }
            if game.won && reviewing { reviewBar }
        }
        .onChange(of: game.state) { _, s in
            if s != .playing { probing = false }   // 게임 끝/리셋 → 발동 대기 해제
            if s == .playing { reviewing = false } // 새 판 시작 → 복기 해제
        }
        .onAppear {
            guard !wiredInventory else { return }
            wiredInventory = true
            // 자동깃발: 보유 인벤토리에서 채우고 쓸 때마다 영구 차감한다.
            // (init이 supplier 주입 전에 새 판을 만들므로, 주입 직후 보유량을 다시 읽어 채운다)
            game.autoFlagSupplier = { RankingStore.shared.ownedFlags }
            game.onConsumeAutoFlag = { _ = RankingStore.shared.consumeFlag() }
            game.converterSupplier = { RankingStore.shared.ownedConverters }
            game.onConsumeConverter = { _ = RankingStore.shared.consumeConverter() }
            game.onGoldenMineFound = {   // 변환기로 만든 황금지뢰를 깃발로 발견하면 개당 코인 보상
                RankingStore.shared.awardGoldenMine()
                Haptics.notify(.success)
            }
            game.loadAutoFlagSupply()
        }
    }

    /// 자동깃발 발동 중 숫자 칸을 탭하면 호출 — 주변 지뢰에 깃발을 꽂고 발동을 끈다.
    private func handleProbe(_ r: Int, _ c: Int) {
        game.useAutoFlag(r, c)
        probing = false
    }

    /// 변환기 발동 — 3초간 활성화하고 도크를 강조한다. 활성 중이거나 보유가 없으면 무시.
    private func fireConverter() {
        guard !converterActive, game.useConverter() else { return }
        Haptics.notify(.success)
        converterActive = true
        DispatchQueue.main.asyncAfter(deadline: .now() + GameModel.converterDuration) {
            converterActive = false
        }
    }

    // MARK: 상단 바

    private var topBar: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Theme.fill))
            }
            .buttonStyle(.plain)
            Spacer()
            VStack(spacing: 1) {
                Text("💎 보물찾기")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundColor(Theme.text)
                Text("혼자 연습")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Theme.textTertiary)
            }
            Spacer()
            Text(timeLabel(game.elapsed))
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 56, alignment: .trailing)
        }
    }

    private var hint: some View {
        Text(flagMode
             ? "🚩 깃발 모드 · 탭=깃발 · 길게=열기 · 숫자 탭=주변 열기"
             : "탭=열기 · 길게=깃발 · 숫자 탭=주변 열기 · 가운데 💎까지")
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(Theme.textTertiary)
            .multilineTextAlignment(.center)
    }

    // MARK: 하단 바

    private var bottomBar: some View {
        HStack(spacing: 10) {
            stat(icon: "💥", label: "지뢰 밟음", value: "\(game.minesHit)")
            stat(icon: "🚩", label: "깃발", value: "\(game.flagCount)")
            Spacer()
            Button {
                Haptics.tap()
                flagMode.toggle()
            } label: {
                Image(systemName: "flag.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(flagMode ? .white : Theme.textSecondary)
                    .frame(width: 46, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11)
                        .fill(flagMode ? Color(red: 0.90, green: 0.30, blue: 0.24) : Theme.fill))
            }
            .buttonStyle(.plain)
            Button {
                Haptics.tap()
                game.newGame()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(Theme.textSecondary)
                    .frame(width: 46, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Theme.fill))
            }
            .buttonStyle(.plain)
        }
    }

    private func stat(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(icon).font(.system(size: 14))
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(Theme.textTertiary)
            }
        }
    }

    // MARK: 승리 오버레이

    private var winOverlay: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(spacing: 14) {
                Text("🏆").font(.system(size: 54))
                Text("보물 발견!")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundColor(.white)
                Text("\(timeLabel(game.elapsed)) · 지뢰 \(game.minesHit)번 밟음")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Color(white: 0.7))
                // 클리어한 보드를 다시 펼쳐 어떤 길로 보물까지 갔는지 본다.
                Button {
                    Haptics.tap(); withAnimation { reviewing = true }
                } label: {
                    Label("보드 보기", systemImage: "map.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(gold)
                        .frame(maxWidth: .infinity).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 12)
                            .stroke(gold.opacity(0.6), lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                HStack(spacing: 10) {
                    Button {
                        Haptics.tap(); game.newGame()
                    } label: {
                        Text("다시")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 110, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12).fill(gold))
                    }
                    .buttonStyle(.plain)
                    Button(action: onClose) {
                        Text("닫기")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 110, height: 48)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.22)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.surface))
        }
    }

    // MARK: 복기 바

    /// 복기 중 화면 하단에 떠서 승리창으로 돌아가는 버튼.
    private var reviewBar: some View {
        VStack {
            Spacer()
            Button {
                withAnimation { reviewing = false }
            } label: {
                Label("결과 보기", systemImage: "rosette")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 22).padding(.vertical, 13)
                    .background(Capsule().fill(gold))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 24)
        }
    }

    // MARK: 헬퍼

    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }
}

#Preview {
    TreasureView(onClose: {})
}
