#!/usr/bin/env bash
# xcode.sh <샵> — 그 샵 프로젝트 폴더 경로를 보여주고 Xcode 를 연다 (아이콘·버전 눈으로 확인, Archive 할 때)
# 사용: bash $SCRIPTS_DIR/xcode.sh demoshop01
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
S="${1:?샵 아이디를 넣어주세요 (예: demoshop01)}"
P="$OUT_DIR/new_$S/$S"
[ -d "$P" ] || { echo "프로젝트 없음: $P"; exit 1; }
echo "폴더: $P"
# Pods(iOS 라이브러리)가 없으면 Xcode 에서 Pods 가 빨갛게 뜨고 빌드 안 됨 → 먼저 준비
if [ ! -d "$P/ios/Pods" ]; then
  echo "Pods 없음 → iOS 준비부터 (flutter build ios --release --no-codesign, 1~2분)…"
  ( cd "$P" && flutter build ios --release --no-codesign ) || { echo "iOS 준비 실패 — 위 오류를 Claude 에게 보여주세요"; exit 1; }
fi
V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$P/ios/Runner/Info.plist")"; Bn="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$P/ios/Runner/Info.plist")"
echo "올라갈 iOS 버전: $V ($Bn)   ← 이게 진짜 값. Xcode General 의 Version/Build(10.0 / 1 등)는 무시"
echo "Xcode 에서 볼 곳:"
echo "  1) 왼쪽 Runner > Runner > Assets > AppIcon  → 아이콘이 업체 것인지"
echo "  2) TARGETS Runner > General > Bundle Identifier 확인 (Version/Build 칸은 무시 — 진짜 값은 위에 출력된 것)"
echo "  3) 아이콘이 안 보이면: Product > Clean Build Folder 후 Xcode 다시 열기"
open "$P/ios/Runner.xcworkspace"
