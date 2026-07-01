import SwiftUI

/// 랭킹 화면 — 난이도별 내 기록(로컬) + 전체 상위 기록(온라인). 닉네임 변경은 '내 정보'에서.
struct RankingView: View {
    let onClose: () -> Void

    @ObservedObject private var store = RankingStore.shared
    @ObservedObject private var gameCenter = GameCenterService.shared
    private var gameCenterReady: Bool { gameCenter.isAuthenticated }
    @State private var difficulty: Difficulty = .beginner
    @State private var onlineByDiff: [Difficulty: [ScoreEntry]] = [:]
    @State private var loadingDiff: Set<Difficulty> = []
    /// "너에게 닿기를"(협동) 온라인 전체 등수 — 로딩 중·오프라인이면 nil.
    @State private var touchRank: Int? = nil

    /// 상단 세그먼트 — 솔로 기록(난이도별) / 대전·협동 전적.
    enum RankTab { case solo, versus }
    @State private var tab: RankTab = .solo

    private let appBackground = Theme.bg
    private let gold = Color(red: 0.95, green: 0.78, blue: 0.30)
    private let coopAccent = Color(red: 0.40, green: 0.70, blue: 0.55)
    private let cardBackground = Theme.fill

    var body: some View {
        ZStack {
            appBackground.ignoresSafeArea()
            VStack(spacing: 16) {
                header
                segmentControl
                if tab == .solo {
                    soloContent
                } else {
                    versusContent
                }
            }
            .padding(.top, 14)
        }
        .task {
            await preloadAll()
            touchRank = await store.touchOnlineRank()
        }
    }

    // MARK: 세그먼트 — 솔로 랭킹 / 대전·협동

    private var segmentControl: some View {
        HStack(spacing: 6) {
            segmentButton(.solo, "솔로 랭킹")
            segmentButton(.versus, "대전·협동")
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 13).fill(Theme.fill))
        .padding(.horizontal, 16)
    }

    private func segmentButton(_ t: RankTab, _ label: String) -> some View {
        let selected = tab == t
        return Button {
            Haptics.tap()
            withAnimation(.easeInOut(duration: 0.2)) { tab = t }
        } label: {
            Text(label)
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(selected ? .black : Theme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: 9).fill(selected ? gold : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: 솔로 랭킹 — 난이도별 내 기록 + 전체 랭킹

    private var soloContent: some View {
        VStack(spacing: 16) {
            difficultyPicker
            // 난이도별 기록 — 좌우로 슬라이드해서 넘긴다(난이도 선택과 동기화).
            TabView(selection: $difficulty) {
                ForEach(Difficulty.allCases) { d in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            myRecordCard(d)
                            onlineSection(d)
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                    .tag(d)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    // MARK: 대전·협동 — 승패 전적 + 협동 최고 기록

    private var versusContent: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 16) {
                raceStatsCard                 // 대전(레이스·지뢰 대결) 누적 승패 — 난이도 무관
                coopBestCard                  // 협동("너에게 닿기를") 최고 기록 + 전체 등수
                coopHint
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
    }

    /// 대전·협동 전적이 어디서 쌓이는지 한 줄 안내.
    private var coopHint: some View {
        Text("대전은 레이스·지뢰 대결의 승패가, 협동은 ‘너에게 닿기를’을 함께 클리어한 기록이 쌓여요.")
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Theme.textTertiary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.top, 4)
    }

    // MARK: 헤더

    private var header: some View {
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
            Text("🏆 랭킹")
                .font(.system(size: 20, weight: .heavy, design: .rounded))
                .foregroundColor(Theme.text)
            Spacer()

            // 게임 센터 대시보드 — 인증됐을 때만 노출(자체 랭킹과 병행).
            if gameCenterReady {
                Button {
                    Haptics.tap()
                    GameCenterService.shared.presentDashboard()
                } label: {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(gold)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Theme.fill))
                }
                .buttonStyle(.plain)
            }

            // 내 닉네임 표시(읽기 전용) — 변경은 '내 정보'에서.
            HStack(spacing: 5) {
                Image(systemName: "person.crop.circle")
                Text(store.nickname).lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(gold)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Capsule().fill(Theme.fill))
        }
        .padding(.horizontal, 16)
    }

    // MARK: 난이도 선택

    private var difficultyPicker: some View {
        HStack(spacing: 8) {
            ForEach(Difficulty.allCases) { d in
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) { difficulty = d }
                } label: {
                    Text(d.rawValue)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(difficulty == d ? .black : Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 10)
                            .fill(difficulty == d ? accent(d) : Theme.fill))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: 대전 전적(전역)

    private var raceStatsCard: some View {
        VStack(spacing: 12) {
            HStack {
                Text("⚔️ 대전 전적")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Theme.text)
                Spacer()
                Text("\(store.raceTotal)전")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
            }
            HStack(spacing: 0) {
                statItem(value: "\(store.raceWins)", label: "승",
                         color: Color(red: 0.30, green: 0.78, blue: 0.45))
                divider
                statItem(value: "\(store.raceLosses)", label: "패",
                         color: Color(red: 0.92, green: 0.40, blue: 0.38))
                if store.raceDraws > 0 {
                    divider
                    statItem(value: "\(store.raceDraws)", label: "무",
                             color: Theme.textSecondary)
                }
                divider
                statItem(value: "\(store.raceWinRate)%", label: "승률", color: gold)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(cardBackground)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(gold.opacity(0.25), lineWidth: 1)))
    }

    // MARK: 협동 최고 기록 (너에게 닿기를)

    /// "너에게 닿기를" 협동 최고 기록 + 온라인 전체 등수. 난이도가 없어 상단에 고정으로 둔다.
    private var coopBestCard: some View {
        HStack(spacing: 14) {
            Text("🤝").font(.system(size: 26))
            VStack(alignment: .leading, spacing: 3) {
                Text("너에게 닿기를 · 협동 최고")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                if let best = store.touchBest {
                    Text(timeLabel(best))
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.text)
                } else {
                    Text("아직 기록 없음")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(Theme.textTertiary)
                }
            }
            Spacer()
            if let rank = touchRank {
                VStack(spacing: 2) {
                    Text("전체")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.textSecondary)
                    Text("\(rank)등")
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundColor(coopAccent)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(cardBackground)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(coopAccent.opacity(0.30), lineWidth: 1)))
    }

    private func statItem(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundColor(color)
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View {
        Rectangle().fill(Theme.fillElevated).frame(width: 1, height: 30)
    }

    // MARK: 내 기록(로컬)

    private func myRecordCard(_ d: Difficulty) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("내 최고 기록")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                if let best = store.bestLocal(d) {
                    Text(timeLabel(best))
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundColor(Theme.text)
                } else {
                    Text("기록 없음")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(Theme.textTertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("클리어 횟수")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Text("\(store.countLocal(d))회")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(Theme.text)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 16)
            .fill(cardBackground)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(accent(d).opacity(0.35), lineWidth: 1)))
    }

    // MARK: 온라인 랭킹

    private func onlineSection(_ d: Difficulty) -> some View {
        let list = onlineByDiff[d] ?? []
        let isLoading = loadingDiff.contains(d)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("전체 랭킹")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(Theme.text)
                Spacer()
                Button {
                    Task { await loadOnline(d) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(Theme.textSecondary)
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }

            if isLoading && list.isEmpty {
                HStack { Spacer(); ProgressView().tint(Theme.textSecondary); Spacer() }
                    .padding(.vertical, 24)
            } else if list.isEmpty {
                Text("아직 등록된 기록이 없어요.\n클리어하면 자동으로 등록됩니다.")
                    .font(.system(size: 13))
                    .foregroundColor(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, entry in
                        rankRow(rank: idx + 1, entry: entry)
                    }
                }
            }
        }
    }

    private func rankRow(rank: Int, entry: ScoreEntry) -> some View {
        let mine = entry.deviceId == store.deviceId
        return HStack(spacing: 12) {
            Text(rankBadge(rank))
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundColor(rank <= 3 ? gold : Theme.textSecondary)
                .frame(width: 34, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 15, weight: mine ? .bold : .medium))
                    .foregroundColor(mine ? gold : Theme.text)
                    .lineLimit(1)
                TitleBadgeView(name: entry.title, size: 9)   // 이름 밑 칭호 배지(없으면 안 그림)
            }
            if mine {
                Text("나")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(gold))
            }
            Spacer()
            Text(timeLabel(entry.timeSec))
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundColor(Theme.text)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 12)
            .fill(mine ? gold.opacity(0.12) : cardBackground))
    }

    // MARK: 헬퍼

    /// 처음 열릴 때 모든 난이도를 미리 불러와 스와이프가 끊기지 않게 한다(현재 난이도 우선).
    private func preloadAll() async {
        await loadOnline(difficulty)
        for d in Difficulty.allCases where d != difficulty {
            await loadOnline(d)
        }
    }

    private func loadOnline(_ d: Difficulty) async {
        loadingDiff.insert(d)
        let result = await store.fetchOnline(d)
        onlineByDiff[d] = result
        loadingDiff.remove(d)
    }

    /// 1·2·3위는 메달, 그 외는 "#N".
    private func rankBadge(_ rank: Int) -> String {
        switch rank {
        case 1: return "🥇"
        case 2: return "🥈"
        case 3: return "🥉"
        default: return "#\(rank)"
        }
    }

    /// 60초 미만은 "X초", 그 이상은 "M:SS".
    private func timeLabel(_ sec: Int) -> String {
        sec < 60 ? "\(sec)초" : String(format: "%d:%02d", sec / 60, sec % 60)
    }

    private func accent(_ d: Difficulty) -> Color {
        switch d {
        case .beginner:     return Color(red: 0.30, green: 0.78, blue: 0.45)
        case .intermediate: return Color(red: 0.25, green: 0.55, blue: 0.95)
        case .expert:       return Color(red: 0.95, green: 0.55, blue: 0.25)
        case .ultimate:     return Color(red: 0.80, green: 0.35, blue: 0.85)
        }
    }
}

#Preview {
    RankingView(onClose: {})
}
