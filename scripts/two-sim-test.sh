#!/bin/bash
# 두 시뮬레이터로 "친구와 대전(방 코드)" 실시간 매칭 테스트.
#   사용법:  ./scripts/two-sim-test.sh          (빌드 + 두 시뮬에 설치·실행)
#           ./scripts/two-sim-test.sh --no-build (이미 빌드돼 있으면 빌드 건너뜀)
#
# 동작:
#   1) iPhone 16 / iPhone 16 Pro 두 대를 부팅
#   2) 빌드(.app)를 두 대에 설치하고 각각 실행
#   끝나면 한쪽에서 [함께하기 ▸ 친구와 대전 ▸ 방 만들기]로 코드 받고,
#   다른 쪽에서 [친구와 대전 ▸ 코드로 참가]에 그 코드를 입력하면 실시간 레이스.
set -e

cd "$(dirname "$0")/.."

APP_ID="com.imjaehyeog.MineApp"
SIM_A="iPhone 16"        # 플레이어 A (방장)
SIM_B="iPhone 16 Pro"    # 플레이어 B (참가)
DERIVED="build/DerivedData"
APP_PATH="$DERIVED/Build/Products/Debug-iphonesimulator/MineApp.app"

if [ "$1" != "--no-build" ]; then
  echo "▶︎ 빌드 중… (--no-build 로 생략 가능)"
  xcodebuild -scheme MineApp -configuration Debug \
    -destination "platform=iOS Simulator,name=$SIM_A" \
    -derivedDataPath "$DERIVED" \
    build >/dev/null
  echo "  빌드 완료"
fi

if [ ! -d "$APP_PATH" ]; then
  echo "✗ .app 을 못 찾음: $APP_PATH  (먼저 빌드하세요)"; exit 1
fi

open -a Simulator

for SIM in "$SIM_A" "$SIM_B"; do
  echo "▶︎ [$SIM] 부팅 + 설치 + 실행"
  xcrun simctl boot "$SIM" 2>/dev/null || true
  xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1 || true
  xcrun simctl install "$SIM" "$APP_PATH"
  xcrun simctl launch "$SIM" "$APP_ID" >/dev/null
done

echo ""
echo "✅ 두 시뮬레이터 실행 완료."
echo "   • [$SIM_A] 함께하기 ▸ 친구와 대전 ▸ 방 만들기 → 6자리 코드 확인"
echo "   • [$SIM_B] 함께하기 ▸ 친구와 대전 ▸ 코드로 참가 → 코드 입력"
echo "   두 화면에 같은 보드가 깔리고 진행률이 실시간 동기화되면 성공."
echo ""
echo "ℹ︎ 콘솔 로그(Firestore 오류·색인 링크 확인):"
echo "   xcrun simctl spawn booted log stream --predicate 'process == \"MineApp\"' --level debug"
