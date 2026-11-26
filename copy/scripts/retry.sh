#!/usr/bin/env bash
# retry.sh <android|ios> [샵…]  — 콘솔(Analytics) 실패 샵만 모아 체크박스로 골라서 다시 돌림
#   bash $SCRIPTS_DIR/retry.sh ios     → 실패 샵이 전부 [x] 로 뜸 → 스페이스로 빼고 → 엔터
#   bash .../retry.sh ios demoshop01 demoshop02                 → 이 샵들 중 실패한 것만
#   LIST=1 bash .../retry.sh ios                              → 목록만 보기 (안 돌림)
#   실패 = 한 번도 PASS 가 없는 샵 (실패했다가 나중에 PASS 한 샵은 안 보임). 근거: logs/analytics_<샵>_<os>_*.txt
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
CSV="$SHOPS_CSV"
OS="$1"; shift
[ "$OS" = android ] || [ "$OS" = ios ] || { echo "첫 칸은 android 또는 ios"; exit 1; }
ONLY=" $* "
name() { awk -F, -v s="$1" '$1==s{print $5; exit}' "$CSV" 2>/dev/null; }

# 샵별: PASS 가 한 번이라도 있으면 통과, 없으면 실패 (마지막 시도 시각 같이)
FAILS=(); PASSN=0
for s in $(ls "$D"/logs/analytics_*_"$OS"_*.txt 2>/dev/null | sed -E "s#.*/analytics_(.*)_${OS}_[0-9-]+\.txt#\1#" | sort -u); do
  [ "$ONLY" != "  " ] && [[ "$ONLY" != *" $s "* ]] && continue
  if grep -qh "^# $s $OS PASS" "$D"/logs/analytics_"$s"_"$OS"_*.txt 2>/dev/null; then PASSN=$((PASSN+1)); else FAILS+=("$s"); fi
done

echo "================ $OS 콘솔 — 통과 ${PASSN}개 / 아직 실패 ${#FAILS[@]}개 ================"
[ ${#FAILS[@]} -eq 0 ] && { echo "✅ 다시 돌릴 샵 없음"; exit 0; }
ITEMS=(); ROWS=""
for s in "${FAILS[@]}"; do
  t="$(ls "$D"/logs/analytics_"$s"_"$OS"_*.txt | grep -oE '[0-9]{8}-[0-9]{6}' | sort | tail -1)"   # 마지막 시도 시각
  ROWS+="$t $s"$'\n'
done
# 마지막 시도 시각 순서 (오래된 것 위 → 최신이 아래)
while read -r t s; do
  [ -z "$s" ] && continue
  n="$(name "$s")"; L="$(printf '%-16s 마지막 %s  %s' "$s" "${t:4:2}/${t:6:2} ${t:9:2}:${t:11:2}" "${n:-?}")"
  echo "  ❌ $L"; ITEMS+=("$s|$L")
done <<< "$(printf '%s' "$ROWS" | sort)"
[ "$LIST" = 1 ] && exit 0

TMP="$(mktemp)"; python3 "$SCRIPTS_DIR/pick.py" "$TMP" "${ITEMS[@]}" </dev/tty >/dev/tty
PICK=(); while read -r s; do [ -n "$s" ] && PICK+=("$s"); done < "$TMP"; rm -f "$TMP"
[ ${#PICK[@]} -eq 0 ] && { echo "고른 샵 없음 → 끝"; exit 0; }
echo "▶ 다시 돌림 ${#PICK[@]}개: $(for s in "${PICK[@]}"; do printf '%s(%s) ' "$(name "$s")" "$s"; done)"
[ "$OS" = ios ] && echo "   (아이폰 배터리 40%↑ 또는 케이블 연결 / 도는 동안 Xcode 창의 버튼은 누르지 말기)"

trap ':' INT; CR=()
for s in "${PICK[@]}"; do
  echo; echo "==== 📊 $(name "$s") ($s) 콘솔 (다시) ===="
  bash "$SCRIPTS_DIR/analytics.sh" "$OS" "$s" && CR+=("✅ $(name "$s") ($s)") || CR+=("❌ $(name "$s") ($s)")
done
trap - INT
echo; echo "================ 다시 돌린 결과 ================"; printf '  %s\n' "${CR[@]}"
printf '%s\n' "${CR[@]}" | grep -q '❌' && echo "다음: 같은 명령 한 번 더 (통과한 샵은 이제 목록에서 빠짐) → 계속 ❌ 면 이 화면을 Claude 에게" \
  || echo "다음: 배포_관리 계획 시트 '폰 테스트($([ $OS = ios ] && echo iOS || echo 안드))' 칸에 O"
