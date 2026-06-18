import Foundation
import AuthenticationServices
import CryptoKit
import Security
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// Apple 로그인 연동 결과.
/// - linked: 익명 계정을 그대로 Apple로 승격(같은 uid 유지) → 로컬 데이터를 클라우드로 백업한다.
/// - switched: 이미 그 Apple ID로 만든 영구계정이 있어 그쪽으로 전환(새 폰/재설치) → 클라우드에서 복원한다.
/// - cancelled: 사용자가 로그인 시트를 닫음.
/// - failed: 그 외 오류.
enum AppleLinkOutcome {
    case linked(uid: String, suggestedName: String?)
    case switched(uid: String, suggestedName: String?)
    case cancelled
    case failed(Error)
}

enum AppleAuthError: LocalizedError {
    case noFirebase
    case badCredential
    case missingNonce
    case missingToken

    var errorDescription: String? {
        switch self {
        case .noFirebase:    return "로그인 모듈을 사용할 수 없습니다."
        case .badCredential: return "Apple 자격증명을 읽지 못했습니다."
        case .missingNonce:  return "보안 토큰(nonce)이 없습니다. 다시 시도해 주세요."
        case .missingToken:  return "Apple ID 토큰을 받지 못했습니다."
        }
    }
}

/// Sign in with Apple ↔ Firebase 연동.
/// 익명 사용자를 Apple 계정으로 link(승격)하거나, 이미 영구계정이 있으면 그쪽으로 signIn 전환한다.
/// 데이터 백업/복원은 호출부(ProfileView)가 `AppleLinkOutcome`을 받아 RankingStore에 위임한다.
/// Firebase SDK가 없으면(canImport 실패) 전부 no-op이라 오프라인 빌드에 영향이 없다.
@MainActor
final class AppleAuthService: ObservableObject {
    static let shared = AppleAuthService()

    /// Apple 계정이 연동돼 있는지(현재 사용자의 providerData에 apple.com이 있는지).
    @Published private(set) var isLinked: Bool = false
    /// 표시용 이메일(있을 때).
    @Published private(set) var email: String?

    /// 진행 중인 로그인 시도의 raw nonce. onRequest에서 발급하고 onCompletion에서 사용한다.
    private var currentNonce: String?

    private init() {
        refreshState()
    }

    /// 현재 Firebase 사용자 상태로 연동 여부/이메일을 갱신한다.
    func refreshState() {
        #if canImport(FirebaseAuth)
        let user = Auth.auth().currentUser
        let appleProvider = user?.providerData.first { $0.providerID == "apple.com" }
        isLinked = appleProvider != nil
        email = appleProvider?.email ?? user?.email
        #endif
    }

    // MARK: - SignInWithAppleButton 연동

    /// onRequest에서 호출 — 새 nonce를 발급해 저장하고, 요청에 scope와 해시된 nonce를 채운다.
    func configure(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonceString()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    /// onCompletion에서 호출 — Apple 응답을 Firebase 자격증명으로 바꿔 link 또는 signIn 한다.
    func handle(_ result: Result<ASAuthorization, Error>) async -> AppleLinkOutcome {
        switch result {
        case .failure(let error):
            if let asError = error as? ASAuthorizationError, asError.code == .canceled {
                return .cancelled
            }
            return .failed(error)

        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                return .failed(AppleAuthError.badCredential)
            }
            guard let nonce = currentNonce else {
                return .failed(AppleAuthError.missingNonce)
            }
            guard let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                return .failed(AppleAuthError.missingToken)
            }
            // fullName은 그 Apple ID로 이 앱에 "처음" 로그인할 때만 채워진다 → 지금 잡아 둔다.
            let suggestedName = Self.displayName(from: credential.fullName)

            #if canImport(FirebaseAuth)
            let firebaseCredential = OAuthProvider.appleCredential(
                withIDToken: idToken,
                rawNonce: nonce,
                fullName: credential.fullName)
            return await linkOrSignIn(firebaseCredential, suggestedName: suggestedName)
            #else
            return .failed(AppleAuthError.noFirebase)
            #endif
        }
    }

    #if canImport(FirebaseAuth)
    /// 익명 사용자면 link(승격), 이미 그 Apple 계정이 쓰이는 중이면 그 계정으로 signIn 전환.
    private func linkOrSignIn(_ credential: AuthCredential, suggestedName: String?) async -> AppleLinkOutcome {
        do {
            let result: AuthDataResult
            if let user = Auth.auth().currentUser {
                result = try await user.link(with: credential)   // 같은 uid 유지하며 Apple로 승격
            } else {
                result = try await Auth.auth().signIn(with: credential)
            }
            refreshState()
            return .linked(uid: result.user.uid, suggestedName: suggestedName)
        } catch {
            let nsError = error as NSError
            // 이미 그 Apple ID로 만든 영구계정이 있음(= 새 폰/재설치). 그 계정으로 전환한다.
            // ★ 원본 credential은 소비됐을 수 있어 userInfo의 갱신본을 써야 안정적이다.
            if nsError.code == AuthErrorCode.credentialAlreadyInUse.rawValue {
                let updated = (nsError.userInfo[AuthErrorUserInfoUpdatedCredentialKey] as? AuthCredential) ?? credential
                do {
                    let result = try await Auth.auth().signIn(with: updated)
                    refreshState()
                    return .switched(uid: result.user.uid, suggestedName: suggestedName)
                } catch {
                    return .failed(error)
                }
            }
            return .failed(error)
        }
    }
    #endif

    // MARK: - nonce 유틸 (Firebase 공식 권장 패턴)

    /// 암호학적 난수 nonce. Apple에는 SHA256 해시를, Firebase에는 이 raw 값을 보낸다(뒤바꾸면 거부됨).
    static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        var randomBytes = [UInt8](repeating: 0, count: length)
        let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
        if status != errSecSuccess {
            fatalError("SecRandomCopyBytes 실패 (OSStatus \(status))")
        }
        let charset: [Character] =
            Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        return String(randomBytes.map { charset[Int($0) % charset.count] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8))
            .compactMap { String(format: "%02x", $0) }
            .joined()
    }

    /// Apple이 준 이름 구성요소를 표시용 문자열로. 비어 있으면 nil.
    static func displayName(from components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let formatter = PersonNameComponentsFormatter()
        let name = formatter.string(from: components).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }
}
