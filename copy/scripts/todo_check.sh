#!/usr/bin/env bash
#
# todo_check.sh <phone|analytics> <android|ios> <날짜YYYYMMDD> 샵1 샵2 ...
#   원래 돌리려던 샵 목록을 넣으면, 그 날짜 로그에서 "끝난 것 / 아직인 것"을 나누고 다시 돌릴 명령을 만들어 줌 (읽기만 함).
#   phone     : logs/phone_<날짜>-*.txt 에 "<샵> <os> ... 설치OK" 가 있으면 완료
#   analytics : logs/analytics_<샵>_<os>_<날짜>-*.txt 에 "# <샵> <os> PASS" 줄이 있으면 완료 (FAIL·판정 없음 = 아직)
#   로그 폴더가 다른 곳이면: LOGD=/경로/logs bash todo_check.sh ...
#   예) 특정 날짜 기록 기준:  bash todo_check.sh phone ios 20261019 demoshop01 demoshop02 ...
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
LOGD="${LOGD:-$LOG_DIR}"
KIND="$1"; OS="$2"; DAY="$3"; shift 3 2>/dev/null
[ "$KIND" = phone ] || [ "$KIND" = analytics ] || { echo "첫 칸은 phone 또는 analytics"; exit 1; }
[ "$OS" = android ] || [ "$OS" = ios ] || { echo "둘째 칸은 android 또는 ios"; exit 1; }
case "$DAY" in [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;; *) echo "셋째 칸은 날짜 8자리 (예: 20261019)"; exit 1;; esac
[ $# -gt 0 ] || { echo "샵 아이디를 넣어주세요"; exit 1; }
[ -d "$LOGD" ] || { echo "❌ 로그 폴더 확인 (config.env 의 LOG_DIR): $LOGD 없음"; exit 1; }
DONE=(); LEFT=()
for S in "$@"; do
  ok=0
  if [ "$KIND" = phone ]; then
    for f in "$LOGD"/phone_${DAY}-*.txt; do [ -f "$f" ] && grep -qE "^$S $OS .* 설치OK$" "$f" && { ok=1; break; }; done
  else
    for f in "$LOGD"/analytics_${S}_${OS}_${DAY}-*.txt; do [ -f "$f" ] && grep -qE "^# $S $OS PASS" "$f" && { ok=1; break; }; done
  fi
  if [ $ok = 1 ]; then DONE+=("$S"); else LEFT+=("$S"); fi
done
echo "✅ $DAY 완료 ${#DONE[@]}: ${DONE[*]}"
echo "⬜ 아직 ${#LEFT[@]}: ${LEFT[*]}"
if [ ${#LEFT[@]} -gt 0 ]; then
  echo; echo "다시 돌릴 명령:"
  if [ "$KIND" = phone ]; then echo "CONSOLE=0 bash $SCRIPTS_DIR/phone.sh $OS ${LEFT[*]}"
  else echo "for s in ${LEFT[*]}; do bash $SCRIPTS_DIR/analytics.sh $OS \$s; done"; fi
fi
