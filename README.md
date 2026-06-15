# MineApp 💣

SwiftUI로 만든 macOS 지뢰찾기(Minesweeper) 데스크톱 앱입니다.

![platform](https://img.shields.io/badge/platform-macOS%2014%2B-blue)
![swift](https://img.shields.io/badge/Swift-5%2F6-orange)

## 기능

- **난이도 3단계**: 초급(9×9, 10), 중급(16×16, 40), 고급(16×30, 99)
- **첫 클릭 안전 보장**: 첫 칸과 그 주변 8칸에는 절대 지뢰가 놓이지 않음
- **빈 칸 연쇄 오픈**(flood fill): 주변 지뢰가 0인 칸을 클릭하면 자동으로 펼쳐짐
- **숫자 코드(chord)**: 열린 숫자 칸을 클릭하면 주변 깃발 수가 맞을 때 나머지를 일괄 오픈
- **깃발 표시**: 우클릭으로 깃발 토글, 남은 지뢰 카운터 연동
- **타이머 / 지뢰 카운터 / 표정 버튼**(🙂😎😵)
- **승/패 판정**: 패배 시 모든 지뢰 공개, 오답 깃발은 ❌ 표시

## 조작법

| 동작 | 방법 |
|------|------|
| 칸 열기 | 좌클릭 |
| 깃발 꽂기/빼기 | 우클릭 |
| 주변 일괄 열기 | 열린 숫자 칸 좌클릭(주변 깃발 수 == 숫자일 때) |
| 새 게임 | 상단 표정 버튼 클릭 |
| 난이도 변경 | 상단 세그먼트 선택 |

## 실행 방법

### Xcode로 실행
```bash
open MineApp.xcodeproj
```
Xcode에서 `⌘R`.

### 명령줄로 빌드 & 실행
```bash
xcodebuild -scheme MineApp -configuration Debug -destination 'platform=macOS' build
open ~/Library/Developer/Xcode/DerivedData/MineApp-*/Build/Products/Debug/MineApp.app
```

## 로직 검증(헤드리스 셀프테스트)

UI 없이 게임 규칙을 자동 검증합니다.
```bash
"$(find ~/Library/Developer/Xcode/DerivedData/MineApp-*/Build/Products/Debug -name MineApp -type f)" --selftest
```
첫 클릭 안전, 지뢰 배치 수, 숫자 정확성, 깃발 카운트, 승/패 판정 등 54개 항목을 확인합니다.

## 프로젝트 구조

```
MineApp/
├── MineApp.xcodeproj
├── MineApp/
│   ├── MineAppApp.swift        # 앱 진입점 (+ --selftest 훅)
│   ├── ContentView.swift       # 전체 화면 레이아웃
│   ├── CellView.swift          # 한 칸 렌더링
│   ├── GameModel.swift         # 게임 로직 (지뢰 배치/오픈/판정)
│   ├── RightClickCatcher.swift # 우클릭 감지 (NSViewRepresentable)
│   ├── SelfTest.swift          # 헤드리스 로직 검증
│   ├── Assets.xcassets
│   └── MineApp.entitlements    # App Sandbox
├── .gitignore
└── README.md
```

## 요구 사항

- macOS 14.0+
- Xcode 16+

---
🤖 Generated with [Claude Code](https://claude.com/claude-code)
