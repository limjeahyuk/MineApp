import Foundation
#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

/// 계정 연동 결과(Apple·Google 공통).
/// - linked: 익명 계정을 그대로 승격(같은 uid 유지) → 로컬 데이터를 클라우드로 백업한다.
/// - switched: 이미 그 계정으로 만든 영구계정이 있어 그쪽으로 전환(새 폰/재설치) → 클라우드에서 복원한다.
/// - cancelled: 사용자가 로그인을 취소함.
/// - failed: 그 외 오류.
enum LinkOutcome {
    case linked(uid: String, suggestedName: String?)
    case switched(uid: String, suggestedName: String?)
    case cancelled
    case failed(Error)
}

#if canImport(FirebaseAuth)
/// 익명 사용자면 link(승격), 이미 그 자격증명이 쓰이는 중이면 그 계정으로 signIn 전환한다.
/// Apple·Google 등 provider 공통 — 넘어오는 credential만 다르다.
@MainActor
func firebaseLinkOrSignIn(_ credential: AuthCredential, suggestedName: String?) async -> LinkOutcome {
    do {
        let result: AuthDataResult
        if let user = Auth.auth().currentUser {
            result = try await user.link(with: credential)   // 같은 uid 유지하며 승격
        } else {
            result = try await Auth.auth().signIn(with: credential)
        }
        return .linked(uid: result.user.uid, suggestedName: suggestedName)
    } catch {
        let nsError = error as NSError
        // 이미 그 계정으로 만든 영구계정이 있음(= 새 폰/재설치). 그 계정으로 전환한다.
        // ★ 원본 credential은 소비됐을 수 있어 userInfo의 갱신본을 써야 안정적이다.
        if nsError.code == AuthErrorCode.credentialAlreadyInUse.rawValue {
            let updated = (nsError.userInfo[AuthErrorUserInfoUpdatedCredentialKey] as? AuthCredential) ?? credential
            do {
                let result = try await Auth.auth().signIn(with: updated)
                return .switched(uid: result.user.uid, suggestedName: suggestedName)
            } catch {
                return .failed(error)
            }
        }
        return .failed(error)
    }
}
#endif
