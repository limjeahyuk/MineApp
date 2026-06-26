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
- 코드는 헷갈리는 글자(0·O·1·I·L) 제외한 영숫자 6자리(`MineApp/Multiplayer/Multiplayer.swift`의 `RoomCode`).

### ⚠️ Firestore 복합 색인 필요
방 코드/대기열 조회는 두 필드를 함께 거릅니다. 처음 실행 시 Firestore가
"색인을 만들라"는 오류 링크를 콘솔 로그에 띄우면, 그 링크를 눌러 색인을 생성하세요(자동 안내).
대상 쿼리:
- `matches` : `status` + `difficulty`  (자동 대기열)
- `matches` : `roomCode` + `status`     (방 코드 참가)

> SDK를 처음 추가해 컴파일하면 Firestore API 시그니처 관련 사소한 조정이 필요할 수 있습니다.
> 그때 알려주시면 `FirebaseMatchService.swift` 를 함께 맞추겠습니다.

## 🚀 지뢰 대결(실시간 공유 보드) — Realtime Database 활성화

지뢰 대결은 **한 보드를 둘이 실시간 공유**(열기·깃발 동기화)합니다. 이 부분은 **빠른 응답**과
**쓰기량**이 중요해서 Firestore가 아니라 **Realtime Database(RTDB)**로 동기화합니다.
> ⚠️ Firestore로 두면 열기/깃발마다 쓰기가 발생해 **무료 일일 쓰기 한도(2만/일)를 금방 초과**하고
> 응답도 0.1~0.3초로 느립니다. RTDB는 쓰기당 과금이 아니고 지연도 ~20~80ms로 훨씬 빠릅니다.

아래를 마치면 코드가 `#if canImport(FirebaseDatabase)`로 **자동 전환**됩니다(매칭은 그대로 Firestore, 보드만 RTDB).

### 1. 콘솔에서 Realtime Database 켜기
1. [Firebase 콘솔](https://console.firebase.google.com) ▸ 프로젝트(`mineapp-aabc8`) ▸ **Realtime Database**
2. **데이터베이스 만들기** → 위치 선택(예: `asia-southeast1` 또는 미국 기본) → **테스트 모드**로 시작
3. 규칙(개발용, 나중에 강화):
   ```json
   {
     "rules": {
       "boards": {
         "$matchId": { ".read": true, ".write": true }
       }
     }
   }
   ```

### 2. plist에 DATABASE_URL — ✅ 적용됨
- `MineApp/GoogleService-Info.plist`에 `DATABASE_URL = https://mineapp-aabc8-default-rtdb.firebaseio.com` 추가 완료.
- (콘솔에서 plist를 다시 받아 교체해도 됩니다 — 같은 키가 들어 있음.)

### 3. FirebaseDatabase 추가 (SPM) — ✅ 적용됨
- `project.pbxproj`에 `FirebaseDatabase` 제품 의존성을 추가해 빌드에 포함했습니다(FirebaseCore/Firestore와 동일 패턴).
- 빌드하면 `canImport(FirebaseDatabase)`가 켜져 `pushReveal`/`pushFlag`/보드 구독이 자동으로 RTDB 경로를 씁니다.

### 완료 후
- 같은 방의 두 기기가 `boards/<matchId>` 노드를 공유 → 열기·깃발이 즉시 동기화됩니다.
- 검증: `--matchtest`(아래) 가 RTDB 경로로 "공유 보드 OK"를 찍습니다.
  ```bash
  xcrun simctl launch booted com.imjaehyeog.MineApp --matchtest
  ```

## 🔒 출시용 잠금 규칙 (출시 직전에 적용 — 그 전엔 테스트 모드 유지)

> 현재는 개발 편의로 **테스트 모드(누구나 읽기/쓰기)**. 출시 전 아래로 교체하세요.
> 두 단계로 나눴습니다. **A(최소)**는 코드 수정 없이 바로 가능, **B(권장)**는 작은 코드 수정이 필요합니다.

### 0. 먼저: 익명 인증 켜기 (잠금의 전제)
1. 콘솔 ▸ **Authentication** ▸ 시작하기 ▸ **익명(Anonymous)** 사용 설정
2. `FirebaseAuth`를 빌드에 추가(이미 firebase 패키지 있음 → 제품만 추가)
3. 앱 시작 시 익명 로그인: `Auth.auth().signInAnonymously()` (예: `AppDelegate.didFinishLaunching` 또는 매칭 직전)

### A. 최소 잠금 — "로그인한 사용자만" (코드 수정 0)
외부 비인증 REST 접근을 막는다. 익명 인증만 켜면 바로 동작.

**Realtime Database 규칙**
```json
{
  "rules": {
    "boards": {
      "$matchId": { ".read": "auth != null", ".write": "auth != null" }
    }
  }
}
```
**Firestore 규칙**
```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    match /matches/{id} { allow read, write: if request.auth != null; }
    // ⚠️ 랭킹 컬렉션. 이 줄이 없으면 scores는 기본 거부되어
    //    기록 제출/조회가 전부 막힌다(다른 폰에서 랭킹이 안 보임).
    match /scores/{id}  { allow read, write: if request.auth != null; }
  }
}
```

### B. 권장 잠금 — "그 방 참가자만"
> 전제 코드 수정: `FirebaseMatchService`의 `myId`를 **랜덤 UUID 대신 `Auth.auth().currentUser?.uid`**로 쓰고,
> 매치 문서의 `hostId`/`guestId`와 RTDB `boards/<id>/members/<uid>=true`에 **인증 uid**를 저장하도록 바꾼다.
> (그래야 규칙이 "이 방의 멤버인가?"를 판별 가능)

**Realtime Database 규칙**
```json
{
  "rules": {
    "boards": {
      "$matchId": {
        ".read": "auth != null && data.child('members').child(auth.uid).exists()",
        ".write": "auth != null && (data.child('members').child(auth.uid).exists() || !data.exists())"
      }
    }
  }
}
```
**Firestore 규칙**
```
rules_version = '2';
service cloud.firestore {
  match /databases/{db}/documents {
    match /matches/{id} {
      allow read:   if request.auth != null;
      allow create: if request.auth != null;
      allow update: if request.auth != null &&
        (resource.data.hostId == request.auth.uid || resource.data.guestId == request.auth.uid
         || resource.data.guestId == null);   // 빈 방 점유 허용
    }
  }
}
```

> 적용 순서 추천: **익명 인증 → A 규칙으로 먼저 잠그고 동작 확인 → B로 코드/규칙 강화.**

## 구조 메모
- `MatchService` (프로토콜) ← `MockMatchService`(오프라인) / `FirebaseMatchService`(온라인)
- 전환 지점: `MultiplayerView.makeService()` — `canImport(FirebaseFirestore)` 로 자동 선택
- 보드 동일성: 공유 `seed` → `GameModel.startSeededGame(seed:safeR:safeC:rule:shared:)` (결정적 생성)
- 매칭/진행률 = **Firestore** `matches`, 지뢰 대결 공유 보드 = **RTDB** `boards/<matchId>`
  (RTDB SDK 없으면 Firestore로 자동 폴백 — 단 위 쓰기 한도 주의)
