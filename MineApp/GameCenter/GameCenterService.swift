import Foundation
import UIKit
#if canImport(GameKit)
import GameKit
#endif

/// Game Center 연동 — 익명/Firebase 랭킹과 **병행**한다(기존 랭킹은 그대로 유지).
/// 솔로 최고기록(난이도별)·대전 누적 승수 리더보드와 업적을 제출한다.
///
/// App Store Connect에서 아래 ID와 **동일하게** 리더보드/업적을 만들어야 실제로 반영된다.
/// (ID가 없으면 제출이 조용히 무시될 뿐 앱은 정상 동작한다.)
@MainActor
final class GameCenterService: NSObject, ObservableObject {
    static let shared = GameCenterService()
    private override init() {}

    /// 인증 성공 여부 — 미인증이면 제출/대시보드는 조용히 무시.
    @Published private(set) var isAuthenticated = false

    // MARK: - ID 카탈로그 (App Store Connect와 동일해야 함)

    enum LeaderboardID {
        /// 솔로 최고기록(초) — 난이도별. ASC에서 정렬을 "낮은 값이 좋음"으로 설정할 것.
        static func soloTime(_ d: Difficulty) -> String {
            switch d {
            case .beginner:     return "solo_time_beginner"
            case .intermediate: return "solo_time_intermediate"
            case .expert:       return "solo_time_expert"
            case .ultimate:     return "solo_time_ultimate"
            }
        }
        /// 대전 누적 승수 — 높은 값이 좋음.
        static let raceWins = "race_wins"
    }

    enum AchievementID {
        static let firstWin   = "first_win"      // 첫 대전 승리
        static let wins50     = "wins_50"        // 대전 50승
        static let wins100    = "wins_100"       // 대전 100승
        static let firstClear = "first_clear"    // 첫 솔로 클리어
        static let clearAll   = "clear_all_diff" // 모든 난이도 클리어
    }

    // MARK: - 인증

    /// 앱 시작 시 한 번 호출. 인증 UI가 필요하면 자동으로 표시된다.
    func authenticate() {
        #if canImport(GameKit)
        GKLocalPlayer.local.authenticateHandler = { [weak self] viewController, error in
            guard let self else { return }
            if let viewController {
                // 첫 로그인 등 인증 화면이 필요할 때 — 최상위 VC 위에 표시.
                Self.topViewController()?.present(viewController, animated: true)
                return
            }
            if let error {
                print("[GameCenter] 인증 실패: \(error.localizedDescription)")
                self.isAuthenticated = false
                return
            }
            self.isAuthenticated = GKLocalPlayer.local.isAuthenticated
            if self.isAuthenticated {
                print("[GameCenter] 인증 성공: \(GKLocalPlayer.local.alias)")
                // 인증 직후 현재 누적 기록을 한 번 동기화한다(앱을 새 기기에 깔았을 때 등).
                RankingStore.shared.syncToGameCenter()
            }
        }
        #endif
    }

    // MARK: - 점수 제출

    /// 솔로 최고기록(초) 제출 — 개인 신기록일 때만 호출하면 충분(낮을수록 좋음).
    func submitSoloTime(_ seconds: Int, difficulty: Difficulty) {
        submit(seconds, leaderboardID: LeaderboardID.soloTime(difficulty))
    }

    /// 대전 누적 승수 제출 — 승리 기록 시 현재 누적값을 그대로 올린다.
    func submitRaceWins(_ wins: Int) {
        submit(wins, leaderboardID: LeaderboardID.raceWins)
    }

    private func submit(_ value: Int, leaderboardID: String) {
        #if canImport(GameKit)
        guard isAuthenticated else { return }
        GKLeaderboard.submitScore(value, context: 0, player: GKLocalPlayer.local,
                                  leaderboardIDs: [leaderboardID]) { error in
            if let error { print("[GameCenter] 점수 제출 실패(\(leaderboardID)): \(error.localizedDescription)") }
        }
        #endif
    }

    // MARK: - 업적

    /// 업적 진행도 보고. percent 0~100. 100이면 달성.
    func reportAchievement(_ id: String, percent: Double) {
        #if canImport(GameKit)
        guard isAuthenticated else { return }
        let ach = GKAchievement(identifier: id)
        ach.percentComplete = max(0, min(100, percent))
        ach.showsCompletionBanner = true
        GKAchievement.report([ach]) { error in
            if let error { print("[GameCenter] 업적 보고 실패(\(id)): \(error.localizedDescription)") }
        }
        #endif
    }

    // MARK: - 대시보드

    /// 게임 센터 대시보드(리더보드·업적)를 띄운다.
    func presentDashboard() {
        #if canImport(GameKit)
        guard isAuthenticated, let top = Self.topViewController() else { return }
        let vc = GKGameCenterViewController(state: .dashboard)
        vc.gameCenterDelegate = self
        top.present(vc, animated: true)
        #endif
    }

    // MARK: - 최상위 VC (RewardedAds와 동일 패턴 — 시트 위에서도 present 가능)

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        let keyWindow = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

#if canImport(GameKit)
extension GameCenterService: GKGameCenterControllerDelegate {
    func gameCenterViewControllerDidFinish(_ gameCenterViewController: GKGameCenterViewController) {
        gameCenterViewController.dismiss(animated: true)
    }
}
#endif
