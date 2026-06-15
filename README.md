# MineApp 💣

SwiftUI로 만든 **iOS(iPhone/iPad) 지뢰찾기(Minesweeper)** 앱입니다. 전체 다크 테마.

![platform](https://img.shields.io/badge/platform-iOS%2017%2B-black)
![swift](https://img.shields.io/badge/Swift-5%2F6-orange)

## 기능

- **난이도 3단계**: 초급(9×9, 10), 중급(16×16, 40), 고급(30×16, 99 · 세로형)
- **다크 테마**: 화면 전체가 어두운 톤, 숫자는 다크 배경에서도 잘 보이도록 밝게 조정
- **반응형 보드**: 화면 너비에 맞춰 칸 크기를 자동 조절하고, 넘치는 고급 보드는 양방향 스크롤로 탐색
- **첫 클릭(탭) 안전 보장**: 첫 칸과 그 주변 8칸에는 절대 지뢰가 놓이지 않음
- **빈 칸 연쇄 오픈**(flood fill): 주변 지뢰가 0인 칸을 열면 자동으로 펼쳐짐
- **숫자 코드(chord)**: 열린 숫자 칸을 탭하면 주변 깃발 수가 맞을 때 나머지를 일괄 오픈
- **깃발 표시**: 길게 누르기로 깃발 토글(+햅틱), 남은 지뢰 카운터 연동
- **타이머 / 지뢰 카운터 / 표정 버튼**(🙂😎😵), 승/패 시 햅틱 피드백
- **승/패 판정**: 패배 시 모든 지뢰 공개, 오답 깃발은 ❌ 표시

## 조작법

| 동작 | 방법 |
|------|------|
| 칸 열기 | 탭 |
| 깃발 꽂기/빼기 | 길게 누르기 (롱프레스) |
| 주변 일괄 열기 | 열린 숫자 칸 탭(주변 깃발 수 == 숫자일 때) |
| 새 게임 | 상단 표정 버튼 탭 |
| 난이도 변경 | 상단 세그먼트 선택 |

## 실행 방법

### Xcode로 실행
```bash
open MineApp.xcodeproj
```
iPhone 시뮬레이터를 선택하고 `⌘R`.

### 명령줄로 빌드 & 실행
```bash
xcodebuild -scheme MineApp -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 16' build

xcrun simctl boot "iPhone 16" 2>/dev/null; open -a Simulator
xcrun simctl install booted "$(find ~/Library/Developer/Xcode/DerivedData/MineApp-*/Build/Products/Debug-iphonesimulator -name MineApp.app -maxdepth 1)"
xcrun simctl launch booted com.imjaehyeog.MineApp
```

## 로직 검증(헤드리스 셀프테스트)

UI 없이 게임 규칙을 자동 검증합니다(시뮬레이터에서 실행).
```bash
xcrun simctl launch --console-pty booted com.imjaehyeog.MineApp --selftest
```
첫 클릭 안전, 지뢰 배치 수, 숫자 정확성, 깃발 카운트, 승/패 판정 등 54개 항목을 확인합니다.

## 프로젝트 구조

```
MineApp/
├── MineApp.xcodeproj
├── MineApp/
│   ├── MineAppApp.swift     # 앱 진입점 (+ 다크 모드 강제, --selftest 훅)
│   ├── ContentView.swift    # 전체 화면 레이아웃 (반응형 보드 + 다크 테마)
│   ├── CellView.swift       # 한 칸 렌더링 (탭=열기 / 롱프레스=깃발)
│   ├── GameModel.swift      # 게임 로직 (지뢰 배치/오픈/판정)
│   ├── Haptics.swift        # 햅틱 피드백 헬퍼
│   ├── SelfTest.swift       # 헤드리스 로직 검증
│   └── Assets.xcassets
├── .gitignore
└── README.md
```

## 요구 사항

- iOS 17.0+
- Xcode 16+

---
🤖 Generated with [Claude Code](https://claude.com/claude-code)
