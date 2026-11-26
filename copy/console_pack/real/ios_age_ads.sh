#!/bin/bash
# 애플 연령 등급 — '광고(Advertising)' 질문만 [예] 로 바꿈 (크롬 자동)
#   bash ios_age_ads.sh demoshop09            ← 먼저 1개만 돌려 보기
#   bash ios_age_ads.sh demoshop10 demoshop11 demoshop07 ...
# 왜: 심사에서 "앱에 광고가 있는 것으로 분석되는데 연령 등급의 '광고'를 예로 선택하지 않았다" 는 안내가 온 샵용
# 샵마다: 앱 정보 → 앱 연령 등급 [편집] → 1단계 '광고' 를 [예] (이미 예이면 아무것도 안 바꾸고 ✅)
#         → 2~6단계는 저장된 답 그대로 [다음] → 7단계 계산된 등급 기록 → [저장]
#         → 저장 뒤 [편집] 을 다시 열어 '광고=예' 로 남았는지 확인(취소로 닫음)
# 이미 답한 다른 질문(앱 내 제어·웹 액세스·사용자 생성 콘텐츠 등)은 안 바꿈. '답이 비어 있는' 질문(다음이 안 켜지는 원인)만 [아니요]/없음 으로 채움(쇼핑몰 앱 전제, 채운 질문은 결과에 표시). 예상과 다르면 그 탭에서 멈추고 다음 샵으로 (⚠)
# ⛔ [심사에 추가] / [심사에 제출] / 심사 메시지 답장은 어디에서도 누르지 않음 → 직접
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬 (비밀번호·인증은 입력하지 않음)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
[ $# -eq 0 ] && { echo "사용법: bash $0 <shop_id> [더 많은 shop_id ...]"; exit 1; }

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/chrome_window.sh"   # 크롬 프로필 고정(CHROME_PROFILE 로 지정, 없으면 첫 프로필)
W=$(chrome_new_window)
[ -z "$W" ] && { echo "❌ 크롬 창 생성 실패 (크롬 설치/자동화 권한 확인)"; exit 1; }
read -r SW SH < <(osascript -e 'tell application "Finder" to set b to bounds of window of desktop
return ((item 3 of b) as text) & " " & ((item 4 of b) as text)' 2>/dev/null)
SW=${SW:-1440}; SH=${SH:-900}
CH setbounds "$W" 0 25 $((SW/2)) $SH >/dev/null
chrome_pid_api   # 프로세스 id 방식(블로그용 크롬이 떠 있어도 평소 크롬만 조작)
waitjs() {  # $1=tab $2=조건 JS(true 가 될 때까지) $3=최대 반복(1초)
  for _ in $(seq "${3:-30}"); do [ "$(tjs "$1" "$2")" = true ] && return 0; sleep 1; done; return 1; }

# 연령 등급 창(다이얼로그) 안에서만 동작하는 JS 조각
DLG="(document.querySelector('[role=dialog]')||document.body)"
# 현재 단계 라벨 ("1단계: 특징" 등)
STEPJS="(()=>{const m=$DLG.innerText.match(/([1-7])단계: [^\n\t]*/); return m?m[0]:''})()"
BTN() { echo "[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='$1'&&!b.disabled).pop()"; }

# 연령 등급 창에서 '광고' 라디오 상태 → on(예) | off(아니요) | none(질문 없음)
ADSJS="(()=>{const d=$DLG; const r=[...d.querySelectorAll('input[type=radio]')].filter(x=>x.name==='advertising'); if(r.length<2) return 'none'; const y=r.find(x=>x.value==='true'); return y.checked?'on':'off'})()"
SETADS="(()=>{const d=$DLG; const y=[...d.querySelectorAll('input[type=radio]')].find(x=>x.name==='advertising'&&x.value==='true'); if(!y) return 'none'; if(!y.checked) y.click(); return 'ok'})()"
# 이 단계에서 '아직 답 안 한' 질문만 아니요/없음 으로 채움 (이미 답한 건 절대 안 바꿈) → ok:<채운 질문들> | odd:<이상한 질문>
FILLJS="(()=>{const d=$DLG; const all=[...d.querySelectorAll('input[type=radio]')].filter(r=>r.name); const names=[...new Set(all.map(r=>r.name))]; const filled=[]; for(const nm of names){const g=all.filter(r=>r.name===nm); if(g.some(r=>r.checked)) continue; const no=g.find(r=>r.value==='false'||r.value==='NONE'); if(!no) return 'odd:'+nm; no.click(); filled.push(nm)} return 'ok:'+filled.join(',')})()"
CLOSE="(()=>{const d=document.querySelector('[role=dialog]'); const b=d&&[...d.querySelectorAll('button')].find(x=>x.innerText.trim()==='취소'); if(!b) return 'nobtn'; b.click(); return 'ok'})()"
openedit() {  # $1=tab → ok | 실패 사유
  local o; o=$(tjs "$1" "(()=>{const h=[...document.querySelectorAll('*')].find(e=>e.children.length===0&&e.innerText&&e.innerText.trim()==='앱 연령 등급'); let e=h; for(let k=0;k<6&&e;k++){e=e.parentElement; const b=[...e.querySelectorAll('button,a')].find(x=>x.innerText.trim()==='편집'); if(b){b.click(); return 'ok'}} return 'none'})()")
  [ "$o" = ok ] && waitjs "$1" "/1단계/.test(($DLG).innerText)" 10 && return 0; return 1; }

ROWS=(); STAMP=$(date +%Y%m%d_%H%M)
rec() { ROWS+=("$1|$2|$S|$3"); }
for S in "$@"; do
  IFS='|' read -r NAME LINK < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print("|".join([r["app_name(최종)"],r["App Store 링크"]])); break
PYEOF
)
  APPID=$(echo "$LINK" | sed -n 's|.*/apps/\([0-9]*\)/.*|\1|p')
  if [ -z "$APPID" ]; then echo "❌ $S: CSV 에서 못 찾음 → 건너뜀"; NAME="$S"; rec "❌" "$NAME" "CSV 에 없음/App Store 링크 없음"; continue; fi
  echo "══ $S · $NAME ══"
  IURL="https://appstoreconnect.apple.com/apps/$APPID/distribution/info"
  T=$(newtab "$IURL")

  # ① 앱 정보 → 앱 연령 등급 [편집]
  if ! waitjs "$T" "location.pathname.endsWith('/distribution/info')&&document.body.innerText.includes('앱 연령 등급')" 45; then
    echo "  ⚠ 앱 정보 화면이 안 열림(로그인/권한 화면?)"; rec "⚠" "$NAME" "앱 정보 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 2
  if ! openedit "$T"; then echo "  ⚠ 연령 등급 [편집] 창이 안 열림"; rec "⚠" "$NAME" "연령 등급 [편집] 창이 안 열림 — 이 탭에서 직접"; continue; fi

  # ② 1단계: 광고 → 예
  SL=$(tjs "$T" "$STEPJS")
  if [[ "$SL" != 1단계* ]]; then echo "  ⚠ 1단계 화면이 아님('$SL')"; rec "⚠" "$NAME" "1단계 화면이 아님('$SL') — 이 탭에서 확인(저장 안 함)"; continue; fi
  AD=$(tjs "$T" "$ADSJS")
  case "$AD" in
    on) echo "  ✅ 광고가 이미 [예] — 바꿀 것 없음"; tjs "$T" "$CLOSE" >/dev/null; rec "✅" "$NAME" "광고가 이미 [예] — 변경 없음(저장 안 함)"; continue ;;
    off) ;;
    *) echo "  ⚠ 1단계에 '광고' 질문이 없음"; rec "⚠" "$NAME" "1단계에 '광고' 질문이 없음 — 질문 구성이 다름, 이 탭에서 확인(저장 안 함)"; continue ;;
  esac
  if [ "$(tjs "$T" "$SETADS")" != ok ]; then echo "  ⚠ 광고 [예] 선택 실패"; rec "⚠" "$NAME" "광고 [예] 선택 실패 — 이 탭에서 직접"; continue; fi
  sleep 1
  if [ "$(tjs "$T" "$ADSJS")" != on ]; then echo "  ⚠ 광고 [예] 가 선택되지 않음"; rec "⚠" "$NAME" "광고 [예] 가 선택되지 않음 — 이 탭에서 직접"; continue; fi
  F=$(tjs "$T" "$FILLJS"); FILLED=""
  case "$F" in ok:*) FILLED="${F#ok:}" ;; *) echo "  ⚠ 1단계 질문 구성이 예상과 다름($F)"; rec "⚠" "$NAME" "1단계 질문 구성이 예상과 다름($F) — 저장 안 함, 이 탭에서 직접"; continue ;; esac
  echo "  ✅ 1단계 — 광고 [예] 선택 (이미 답한 건 그대로${FILLED:+, 답 없던 질문은 '아니요': $FILLED})"

  # ③ 1~6단계: 답은 그대로 [다음]
  FAILWHY=""
  for N in 1 2 3 4 5 6; do
    SL=$(tjs "$T" "$STEPJS")
    if [[ "$SL" != "$N"단계* ]]; then FAILWHY="${N}단계 화면이 아님('$SL')"; break; fi
    if [ "$N" != 1 ]; then F=$(tjs "$T" "$FILLJS"); case "$F" in ok:?*) FILLED="$FILLED $F"; echo "  ℹ ${N}단계 — 답 없던 질문 '아니요': ${F#ok:}" ;; ok:) ;; *) FAILWHY="${N}단계 질문이 예상과 다름($F)"; break ;; esac; sleep 1; fi
    if [ "$(tjs "$T" "(()=>{const b=$(BTN 다음); if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then FAILWHY="${N}단계 [다음] 이 안 켜짐(이 단계에 답 안 한 질문이 있을 수 있음)"; break; fi
    sleep 2
  done
  if [ -n "$FAILWHY" ]; then echo "  ⚠ $FAILWHY — 저장 안 함, 이 탭에서 멈춤"; rec "⚠" "$NAME" "연령 등급 $FAILWHY — 저장 안 함, 이 탭(편집 창)에서 직접"; continue; fi

  # ④ 7단계: 계산된 등급 기록 → [저장]
  SL=$(tjs "$T" "$STEPJS")
  RATE=$(tjs "$T" "(()=>{const t=$DLG.innerText.replace(/\\s+/g,' '); const m=t.match(/계산된 등급 .*?(\\d+\\+)/); return m?m[1]:''})()")
  if [[ "$SL" != 7단계* ]]; then echo "  ⚠ 7단계 화면이 아님('$SL')"; rec "⚠" "$NAME" "7단계 화면이 아님 — 이 탭에서 확인(저장 안 함)"; continue; fi
  echo "  ℹ 7단계 — 계산된 등급 '${RATE:-확인 못 함}'"
  if [ "$(tjs "$T" "(()=>{const b=$(BTN 저장); if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
    echo "  ⚠ 7단계 [저장] 이 안 켜짐"; rec "⚠" "$NAME" "연령 등급 [저장] 이 안 켜짐 — 이 탭에서 직접"; continue; fi
  if ! waitjs "$T" "!document.querySelector('[role=dialog]')||!/7단계/.test(document.querySelector('[role=dialog]').innerText)" 20; then
    echo "  ⚠ 저장 후 창이 안 닫힘"; rec "⚠" "$NAME" "연령 등급 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  sleep 2

  # ⑤ 저장 확인: [편집] 다시 열어 광고=예 인지 보고 취소로 닫음
  if ! openedit "$T"; then echo "  ⚠ 저장 확인용 [편집] 이 안 열림"; rec "⚠" "$NAME" "저장은 했으나 확인용 [편집] 이 안 열림 — 이 탭에서 광고 [예] 인지 직접 확인"; continue; fi
  if [ "$(tjs "$T" "$ADSJS")" = on ]; then
    tjs "$T" "$CLOSE" >/dev/null
    echo "  ✅ 저장 확인 — 광고 [예]"; rec "✅" "$NAME" "광고 [예] 저장·확인 완료 (계산된 등급 ${RATE:-?})${FILLED:+, 답 없어 '아니요'로 채움:$FILLED} — 심사 메시지 답장·제출은 직접"
  else
    tjs "$T" "$CLOSE" >/dev/null
    echo "  ⚠ 저장했는데 광고가 [예] 가 아님"; rec "⚠" "$NAME" "저장 뒤 확인했더니 광고가 [예] 아님 — 이 탭에서 직접"
  fi
done

OK=0; WARN=0; FAIL=0; RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플연령광고_결과_$STAMP.md"
{ echo "# 애플 연령 등급 '광고=예' 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
  echo "| 결과 | 샵 | shop_id | 사유 / 다음 할 일 |"; echo "|---|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do
  IFS='|' read -r ic nm id why <<<"$r"
  case "$ic" in ✅) OK=$((OK+1));; ⚠) WARN=$((WARN+1)); RERUN+=("$id");; *) FAIL=$((FAIL+1));; esac
  printf ' %s %s (%s) — %s\n' "$ic" "$nm" "$id" "$why"
  echo "| $ic | $nm | \`$id\` | $why |" >> "$REPORT"
done
echo; echo " ✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL   (총 ${#ROWS[@]})"
{ echo; echo "**✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL** (총 ${#ROWS[@]})"; } >> "$REPORT"
echo " 📄 결과 파일: $REPORT"
echo "──────── 다음에 할 일 ────────"
[ ${#RERUN[@]} -gt 0 ] && echo " [다시] ⚠ 샵은 원인 확인 후:  bash mobile-deploy-scripts/ios_age_ads.sh ${RERUN[*]}"
echo " ⛔ 스크립트는 [심사에 추가]·[심사에 제출]·심사 메시지 답장을 누르지 않았음 → 연령 등급 저장 뒤 직접"
echo "────────────────────────────────────────"
