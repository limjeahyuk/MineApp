# 멀티플레이(레이스) — Firebase 연결 가이드

레이스 멀티플레이 코드는 이미 모두 작성되어 있습니다. 지금은 **오프라인 목(mock) 상대**로 동작하고,
아래 3단계를 마치면 `#if canImport(FirebaseFirestore)` 가드가 자동으로 켜져 **실제 온라인 매칭**으로 전환됩니다.
(코드 수정은 거의 필요 없습니다.)

## 1. Firebase 프로젝트 만들기
1. [Firebase 콘솔](https://console.firebase.google.com) 접속 → **프로젝트 추가**
2. 프로젝트 생성 후 **iOS 앱 추가**
   - Apple 번들 ID: `com.imjaehyeog.MineApp`
3. **`GoogleService-Info.plist`** 다운로드

## 2. plist 추가
- 다운로드한 `GoogleService-Info.plist` 를 `MineApp/MineApp/` 폴더에 넣기
  (Xcode 프로젝트 네비게이터로 끌어다 넣고 **타깃 MineApp 체크**)
- ⚠️ 이 파일은 앱 식별 정보가 들어 있으니, 공개 저장소라면 `.gitignore` 에 추가 권장:
  ```
  MineApp/GoogleService-Info.plist
  ```

## 3. Firebase SDK 추가 (Swift Package Manager)
Xcode에서:
1. **File ▸ Add Package Dependencies…**
2. URL 입력: `https://github.com/firebase/firebase-ios-sdk`
3. Dependency Rule: **Up to Next Major** (최신)
4. 추가할 라이브러리에서 **`FirebaseFirestore`** 체크 → Add Package
   (의존성으로 `FirebaseCore` 도 함께 들어옵니다)

## 4. Firestore 사용 설정 (콘솔)
1. Firebase 콘솔 ▸ **Firestore Database** ▸ **데이터베이스 만들기**
2. 우선 **테스트 모드**로 시작(개발용). 운영 시 아래 비슷한 규칙으로 제한 권장:
   ```
   rules_version = '2';
   service cloud.firestore {
     match /databases/{db}/documents {
       match /matches/{id} {
         allow read, write: if true;   // TODO: 운영 전 인증 기반으로 강화
       }
     }
   }
   ```

## 완료 후
- 빌드하면 `FirebaseMatchService` 가 자동 활성화되어, **멀티플레이 레이스**(자동 대기열)와
  **친구와 대전**(방 코드)이 실제 온라인으로 동작합니다.
- 같은 시드를 받아 **양쪽 동일 보드**로 레이스하고, 진행률/결과가 실시간 동기화됩니다.

### 친구와 대전(방 코드) 동작
- 홈 ▸ **친구와 대전** ▸ **방 만들기**(난이도 선택) → 6자리 코드 발급(복사·공유 가능) → 상대 입장 대기
- 상대는 홈 ▸ **친구와 대전** ▸ **코드로 참가**에 코드 입력 → 같은 방으로 입장해 레이스 시작
- 코드는 헷갈리는 글자(0·O·1·I·L) 제외한 영숫자 6자리(`MineApp/Multiplayer.swift`의 `RoomCode`).

### ⚠️ Firestore 복합 색인 필요
방 코드/대기열 조회는 두 필드를 함께 거릅니다. 처음 실행 시 Firestore가
"색인을 만들라"는 오류 링크를 콘솔 로그에 띄우면, 그 링크를 눌러 색인을 생성하세요(자동 안내).
대상 쿼리:
- `matches` : `status` + `difficulty`  (자동 대기열)
- `matches` : `roomCode` + `status`     (방 코드 참가)

> SDK를 처음 추가해 컴파일하면 Firestore API 시그니처 관련 사소한 조정이 필요할 수 있습니다.
> 그때 알려주시면 `FirebaseMatchService.swift` 를 함께 맞추겠습니다.

## 구조 메모
- `MatchService` (프로토콜) ← `MockMatchService`(오프라인) / `FirebaseMatchService`(온라인)
- 전환 지점: `MultiplayerView.makeService()` — `canImport(FirebaseFirestore)` 로 자동 선택
- 보드 동일성: 공유 `seed` → `GameModel.startSeededGame(seed:safeR:safeC:)` (결정적 생성)
