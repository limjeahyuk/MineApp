import Foundation
import AuthenticationServices
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif
#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

/// 계정 삭제(회원탈퇴) — App Store 심사 가이드라인 5.1.1(v) 필수 기능.
///
/// 계정 생성(Apple·Google 로그인)을 지원하므로 앱 안에서 계정을 완전히 삭제할 수 있어야 한다.
/// 처리 순서:
///  1) 클라우드 데이터 삭제(users 백업 + scores·touchScores 랭킹 행) — best-effort.
///  2) 연동 계정이면 본인 확인(재인증) + Apple은 토큰 폐기(revoke, Apple 요구사항).
///  3) Firebase 인증 사용자 삭제.
///  4) 로컬 초기화 + 새 익명 계정으로 깨끗하게 다시 시작.
@MainActor
final class AccountDeletionService {
    static let shared = AccountDeletionService()
    private init() {}

    enum DeletionError: LocalizedError {
        case noFirebase
        case reauthCancelled
        case reauthFailed(String)
        case deleteFailed(String)

        var errorDescription: String? {
            switch self {
            case .noFirebase:          return "계정 모듈을 사용할 수 없습니다."
            case .reauthCancelled:     return "본인 확인이 취소되어 삭제하지 않았어요."
            case .reauthFailed(let m): return "본인 확인에 실패했어요: \(m)"
            case .deleteFailed(let m): return "계정 삭제에 실패했어요: \(m)"
            }
        }
    }

    /// 계정과 모든 데이터를 삭제한다. 성공하면 새 익명 계정으로 깨끗하게 다시 시작한다.
    /// 사용자가 본인 확인을 취소하면 `DeletionError.reauthCancelled`를 던지고 아무것도 지우지 않는다.
    func deleteAccount() async throws {
        #if canImport(FirebaseAuth)
        guard let user = Auth.auth().currentUser else {
            // 이미 로그아웃 상태 — 로컬만 정리하고 익명 로그인.
            RankingStore.shared.wipeLocalData()
            try? await Auth.auth().signInAnonymously()
            return
        }
        let uid = user.uid
        let deviceId = RankingStore.shared.deviceId
        let providers = user.providerData.map(\.providerID)

        // 1) 연동 계정이면 먼저 본인 확인(재인증) + Apple은 토큰 폐기.
        //    (재인증을 클라우드 삭제보다 먼저 해 취소 시 데이터를 보존한다.)
        do {
            if providers.contains("apple.com") {
                try await reauthAndRevokeApple(user: user)
            } else if providers.contains("google.com") {
                try await reauthGoogle(user: user)
            }
            // 익명 계정은 재인증 없이 바로 삭제 가능.
        } catch let e as DeletionError {
            throw e
        } catch {
            throw DeletionError.reauthFailed(error.localizedDescription)
        }

        // 2) 클라우드 데이터 삭제(백업·랭킹) — 인증된 상태에서. best-effort.
        await deleteCloudData(uid: uid, deviceId: deviceId)

        // 3) 인증 계정 삭제.
        do {
            try await user.delete()
        } catch {
            throw DeletionError.deleteFailed(error.localizedDescription)
        }

        // 4) 로컬 초기화 + 새 익명 계정으로 재시작.
        RankingStore.shared.wipeLocalData()
        try? await Auth.auth().signInAnonymously()
        AppleAuthService.shared.refreshState()
        GoogleAuthService.shared.refreshState()
        #else
        throw DeletionError.noFirebase
        #endif
    }

    // MARK: - 클라우드 데이터 삭제

    private func deleteCloudData(uid: String, deviceId: String) async {
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore(database: "mineappdatabase")
        // 내 정보 백업 문서
        try? await db.collection("users").document(uid).delete()
        // 난이도별 개인 랭킹 행("{deviceId}_{난이도}")
        for d in Difficulty.allCases {
            try? await db.collection("scores").document("\(deviceId)_\(d.rawValue)").delete()
        }
        // 협동("너에게 닿기를") 랭킹 행
        try? await db.collection("touchScores").document(deviceId).delete()
        #endif
    }

    // MARK: - 재인증 (provider별)

    #if canImport(FirebaseAuth)
    /// Apple: 새 로그인으로 자격증명을 받아 재인증한 뒤, authorizationCode로 토큰을 폐기한다.
    private func reauthAndRevokeApple(user: User) async throws {
        let coordinator = AppleReauthCoordinator()
        let credential: ASAuthorizationAppleIDCredential
        do {
            credential = try await coordinator.run()
        } catch let e as DeletionError {
            throw e
        } catch {
            throw DeletionError.reauthFailed(error.localizedDescription)
        }
        guard let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8),
              let nonce = coordinator.rawNonce else {
            throw DeletionError.reauthFailed("Apple 토큰을 읽지 못했어요.")
        }
        let firebaseCredential = OAuthProvider.appleCredential(
            withIDToken: idToken, rawNonce: nonce, fullName: credential.fullName)
        // 최근 로그인(재인증) — user.delete()의 requiresRecentLogin 충족.
        try await user.reauthenticate(with: firebaseCredential)
        // 토큰 폐기(Apple 요구사항) — 실패해도 삭제 자체는 진행한다(best-effort).
        if let codeData = credential.authorizationCode,
           let code = String(data: codeData, encoding: .utf8) {
            try? await Auth.auth().revokeToken(withAuthorizationCode: code)
        }
    }

    /// Google: 새 로그인으로 자격증명을 받아 재인증한다.
    private func reauthGoogle(user: User) async throws {
        #if canImport(GoogleSignIn) && canImport(FirebaseCore)
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw DeletionError.reauthFailed("Google 설정을 찾지 못했어요.")
        }
        guard let presenter = GoogleAuthService.topViewController() else {
            throw DeletionError.reauthFailed("로그인 화면을 표시할 수 없어요.")
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                throw DeletionError.reauthFailed("Google 토큰을 받지 못했어요.")
            }
            let credential = GoogleAuthProvider.credential(
                withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
            try await user.reauthenticate(with: credential)
        } catch {
            if (error as NSError).code == -5 { throw DeletionError.reauthCancelled }   // 사용자 취소
            throw DeletionError.reauthFailed(error.localizedDescription)
        }
        #else
        throw DeletionError.reauthFailed("Google 모듈을 사용할 수 없어요.")
        #endif
    }
    #endif
}

// MARK: - Apple 재인증 컨트롤러

#if canImport(FirebaseAuth)
/// 계정 삭제용 — 새 Sign in with Apple 세션을 프로그래매틱하게 띄워
/// 자격증명(idToken·authorizationCode)과 raw nonce를 받는다. 재인증 + 토큰 폐기에 쓰인다.
@MainActor
final class AppleReauthCoordinator: NSObject,
    ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {

    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    /// Apple에는 SHA256 해시를, Firebase 재인증에는 이 raw 값을 쓴다.
    private(set) var rawNonce: String?

    func run() async throws -> ASAuthorizationAppleIDCredential {
        let nonce = AppleAuthService.randomNonceString()
        rawNonce = nonce
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = AppleAuthService.sha256(nonce)
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        controller.presentationContextProvider = self
        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
            continuation?.resume(throwing: AccountDeletionService.DeletionError.reauthFailed("Apple 자격증명을 읽지 못했어요."))
            continuation = nil
            return
        }
        continuation?.resume(returning: credential)
        continuation = nil
    }

    func authorizationController(controller: ASAuthorizationController,
                                 didCompleteWithError error: Error) {
        if let asError = error as? ASAuthorizationError, asError.code == .canceled {
            continuation?.resume(throwing: AccountDeletionService.DeletionError.reauthCancelled)
        } else {
            continuation?.resume(throwing: error)
        }
        continuation = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        #if canImport(UIKit)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
        #else
        return ASPresentationAnchor()
        #endif
    }
}
#endif
