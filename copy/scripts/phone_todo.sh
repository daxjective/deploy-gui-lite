#!/usr/bin/env bash
#
# phone_todo.sh <android|ios> 샵1 샵2 ...  — 이번에 돌리려던 샵 중 "아직 설치 안 된 것"만 골라서 다시 돌릴 명령을 만들어 줌
#   언제: phone.sh 실행 중 작업 폴더(드라이브)가 빠지거나 Ctrl+C 로 끊겼을 때 (실패 목록에는 끊긴 뒤 샵이 안 나옴)
#   기준: 오늘 logs/phone_*.txt 에 "<샵> <os> ... 설치OK" 가 있으면 완료. 없으면 남은 것 (프로젝트 없음·끊겨서 못 간 샵 포함)
#   SINCE=HHMM 을 주면 그 시각 이후 로그만 봄.  예) SINCE=1300 bash phone_todo.sh ios 샵1 샵2
#   이 스크립트는 읽기만 함 (설치·삭제 안 함)
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
OS="$1"; shift
[ "$OS" = android ] || [ "$OS" = ios ] || { echo "첫 칸은 android 또는 ios"; exit 1; }
[ $# -gt 0 ] || { echo "샵 아이디를 넣어주세요"; exit 1; }
[ -d "$LOG_DIR" ] || { echo "❌ 작업 폴더 확인 (config.env 의 LOG_DIR): $LOG_DIR 없음"; exit 1; }
TODAY="$(date +%Y%m%d)"; SINCE="${SINCE:-0000}"
DONE=(); LEFT=()
for S in "$@"; do
  ok=0
  for f in "$D"/logs/phone_${TODAY}-*.txt; do
    [ -f "$f" ] || continue
    t="${f##*phone_${TODAY}-}"; t="${t:0:4}"
    [ "$t" -ge "$SINCE" ] 2>/dev/null || continue
    grep -qE "^$S $OS .* 설치OK$" "$f" && { ok=1; break; }
  done
  if [ $ok = 1 ]; then DONE+=("$S"); else LEFT+=("$S"); fi
done
echo "✅ 오늘 설치 완료 ${#DONE[@]}: ${DONE[*]}"
echo "⬜ 아직 ${#LEFT[@]}: ${LEFT[*]}"
if [ ${#LEFT[@]} -gt 0 ]; then
  echo; echo "다시 돌릴 명령:"
  echo "CONSOLE=0 bash $SCRIPTS_DIR/phone.sh $OS ${LEFT[*]}"
fi
