import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseCore)
import FirebaseCore
#endif

/// Google 로그인 ↔ Firebase 연동.
/// 익명 사용자를 Google 계정으로 link(승격)하거나, 이미 영구계정이 있으면 signIn 전환한다.
/// 데이터 백업/복원은 호출부(ProfileView)가 `LinkOutcome`을 받아 RankingStore에 위임한다.
/// GoogleSignIn SDK가 없으면(canImport 실패) no-op이라 빌드에 영향이 없다.
@MainActor
final class GoogleAuthService: ObservableObject {
    static let shared = GoogleAuthService()

    /// Google 계정이 연동돼 있는지(현재 사용자의 providerData에 google.com이 있는지).
    @Published private(set) var isLinked: Bool = false
    /// 표시용 이메일(있을 때).
    @Published private(set) var email: String?

    private init() {
        refreshState()
    }

    /// 현재 Firebase 사용자 상태로 연동 여부/이메일을 갱신한다.
    func refreshState() {
        #if canImport(FirebaseAuth)
        let user = Auth.auth().currentUser
        let google = user?.providerData.first { $0.providerID == "google.com" }
        isLinked = google != nil
        email = google?.email ?? email
        #endif
    }

    /// Google 로그인 화면을 띄우고, 받은 자격증명으로 Firebase에 link/signIn 한다.
    func signIn() async -> LinkOutcome {
        #if canImport(GoogleSignIn) && canImport(FirebaseAuth) && canImport(FirebaseCore)
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            return .failed(GoogleAuthError.noClientID)
        }
        guard let presenter = Self.topViewController() else {
            return .failed(GoogleAuthError.noPresenter)
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let signInResult = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            let gUser = signInResult.user
            guard let idToken = gUser.idToken?.tokenString else {
                return .failed(GoogleAuthError.noIDToken)
            }
            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: gUser.accessToken.tokenString)
            let outcome = await firebaseLinkOrSignIn(credential, suggestedName: gUser.profile?.name)
            refreshState()
            return outcome
        } catch {
            // 사용자가 취소(GIDSignInError.canceled, code -5)하면 조용히 무시한다.
            if (error as NSError).code == -5 { return .cancelled }
            return .failed(error)
        }
        #else
        return .failed(GoogleAuthError.noSDK)
        #endif
    }

    #if canImport(UIKit)
    /// 현재 화면 최상단 뷰컨트롤러(GIDSignIn presenting용).
    static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
            ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
    #endif
}

enum GoogleAuthError: LocalizedError {
    case noSDK
    case noClientID
    case noPresenter
    case noIDToken

    var errorDescription: String? {
        switch self {
        case .noSDK:       return "Google 로그인 모듈을 사용할 수 없습니다."
        case .noClientID:  return "Google 클라이언트 ID를 찾지 못했습니다(GoogleService-Info.plist 확인)."
        case .noPresenter: return "로그인 화면을 표시할 수 없습니다."
        case .noIDToken:   return "Google ID 토큰을 받지 못했습니다."
        }
    }
}
