#!/usr/bin/env bash
# compare_icons.sh <샵> — 업체 원본 / 지금 스토어 앱(ig_) / 새 빌드 아이콘을 흰·검정·체크무늬 배경에 나란히 띄움 (투명 배경 차이가 눈에 보임)
# 사용: bash $SCRIPTS_DIR/compare_icons.sh demoshop01
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"; HD="$LIVE_APPS_DIR"
S="${1:?샵 아이디를 넣어주세요}"
N="$OUT_DIR/new_$S/$S"; IG="$HD/ig_$S/$S"
I1="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"; A1="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png"
mkdir -p "$D/compare"; H="$D/compare/$S.html"
img() { [ -f "$1" ] && echo "<img src=\"file://$1\">" || echo "<span>없음</span>"; }
alpha() { [ -f "$1" ] && sips -g hasAlpha "$1" | tail -1 | awk '{print ($2=="yes")?"투명 배경 있음":"투명 없음(배경 채워짐)"}'; }
{
echo "<!doctype html><meta charset=utf-8><title>$S 아이콘 비교</title><style>
body{font-family:-apple-system,sans-serif;margin:16px} table{border-collapse:collapse} td,th{border:1px solid #ccc;padding:8px;text-align:center;font-size:13px}
img{width:120px;height:120px;display:block;margin:auto} .w{background:#fff}.b{background:#222}.c{background:repeating-conic-gradient(#ccc 0 25%,#fff 0 50%) 50%/16px 16px}</style>
<h2>$S 아이콘 비교</h2><p>체크무늬가 보이면 그 부분이 <b>투명</b>입니다. iOS 는 투명 부분을 검게 칠할 수 있어요.</p>
<table><tr><th>무엇</th><th>흰 배경</th><th>검정 배경</th><th>체크무늬(투명 확인)</th><th>투명 여부</th></tr>"
for row in "업체 원본 icon.png|$IG/assets/icon/icon.png" "지금 스토어 앱 iOS|$IG/$I1" "새 빌드 iOS|$N/$I1" "지금 스토어 앱 안드|$IG/$A1" "새 빌드 안드|$N/$A1"; do
  t="${row%%|*}"; f="${row#*|}"
  echo "<tr><th>$t</th><td class=w>$(img "$f")</td><td class=b>$(img "$f")</td><td class=c>$(img "$f")</td><td>$(alpha "$f")</td></tr>"
done
echo "</table>"
} > "$H"
echo "비교 화면: $H"; open "$H"
