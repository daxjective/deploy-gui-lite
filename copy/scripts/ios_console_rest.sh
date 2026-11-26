#!/bin/bash
# iOS 콘솔(analytics) — ios_shops.txt 중 아직 PASS 안 난 샵만 차례로 실행 (진행 (n/전체) 표시). 끊겨도 다시 실행하면 이어서 함.
#   bash ios_console_rest.sh                    (SINCE 날짜 이후 PASS 는 건너뜀)
#   SINCE=20260101 bash ios_console_rest.sh     (기본값은 아주 옛날 = 모든 PASS 인정)
H="$(cd "$(dirname "$0")" && pwd)"; . "$H/_config.sh"; SINCE=${SINCE:-20000101}; LOGD=${LOGD:-$LOG_DIR}
passed() {  # $1=샵 : SINCE 이후 날짜의 iOS 로그에 PASS 줄이 있으면 0
  local f d
  for f in "$LOGD"/analytics_$1_ios_*.txt; do
    [ -f "$f" ] || continue
    d="${f##*_ios_}"; d="${d%%-*}"
    [ "$d" -ge "$SINCE" ] 2>/dev/null && grep -qE "^# $1 ios PASS" "$f" && return 0
  done; return 1
}
ALL=($(cat "$H/ios_shops.txt")); TODO=()
for S in "${ALL[@]}"; do passed "$S" || TODO+=("$S"); done
echo "▶ 전체 ${#ALL[@]}개 중 PASS ${#ALL[@]}-${#TODO[@]} → 이번에 할 것 ${#TODO[@]}개 (기준 $SINCE 이후 PASS 는 건너뜀)"
i=0
for S in "${TODO[@]}"; do
  i=$((i+1)); echo; echo "════════ ($i/${#TODO[@]}) $S ════════ (남은 $(( ${#TODO[@]} - i ))개)"
  bash $SCRIPTS_DIR/analytics.sh ios "$S"
done
echo; echo "✅ 끝. 남은 것 확인: bash $0 (다시 돌리면 FAIL 난 것만 다시 함)"
