#!/usr/bin/env bash
# ios_check.sh 샵1 샵2 ...  — Xcode 안 열고 Signing·Bundle·버전·아이콘을 터미널로 한 번에 확인
#   예) bash $SCRIPTS_DIR/ios_check.sh demoshop01 demoshop02
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
[ $# -gt 0 ] || { echo "샵 아이디를 넣어주세요"; exit 1; }
echo "인증서(이 Mac 키체인):"; security find-identity -v -p codesigning | grep -E "Apple (Distribution|Development)" | sed -E "s/^ *[0-9]+\) [0-9A-F]+ /  /"
printf "\n%-16s %-30s %-12s %-10s %-12s %-6s %s\n" 샵 "Bundle ID" 팀 서명 "버전(빌드)" 아이콘 결과
for S in "$@"; do
  P="$OUT_DIR/new_$S/$S"
  [ -d "$P/ios" ] || { echo "$S  ❌ iOS 프로젝트 없음"; continue; }
  [ -d "$P/ios/Pods" ] || ( cd "$P" && flutter build ios --release --no-codesign >/dev/null 2>&1 )   # Pods 준비
  BS="$(xcodebuild -workspace "$P/ios/Runner.xcworkspace" -scheme Runner -configuration Release -showBuildSettings 2>/dev/null)"
  get() { echo "$BS" | awk -F' = ' -v k="    $1" '$1==k{print $2; exit}'; }
  BID="$(get PRODUCT_BUNDLE_IDENTIFIER)"; TEAM="$(get DEVELOPMENT_TEAM)"; STY="$(get CODE_SIGN_STYLE)"; STY="${STY:-Automatic}"   # 안 적혀 있으면 Xcode 기본 = Automatic
  PL="$P/ios/Runner/Info.plist"
  V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL")($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PL"))"
  ICON="$(ls "$P/ios/Runner/Assets.xcassets/AppIcon.appiconset/"*1024*.png >/dev/null 2>&1 && echo O || echo X)"
  OK=O; [ -n "$TEAM" ] && [ "$STY" = Automatic ] && [ "$ICON" = O ] && [ -n "$BID" ] || OK=X
  printf "%-16s %-30s %-12s %-10s %-12s %-6s %s\n" "$S" "$BID" "${TEAM:--}" "${STY:--}" "$V" "$ICON" "$([ $OK = O ] && echo ✅ || echo ❌)"
done
echo; echo "아이콘 그림 자체는 검사(verify_shops.sh)가 스토어 아이콘과 비교함. 이상할 때만 compare_icons.sh"
