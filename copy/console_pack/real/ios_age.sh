#!/bin/bash
# (광고 질문은 [예] 로 답함 — 광고 있는 앱이라 '아니요' 면 심사 거절됨)
# 애플 연령 등급 질문 + [심사에 추가] (크롬 자동) — "심사에 추가할 수 없음: 필수 연령 등급 관련 질문에 답변해야 합니다" 가 뜨는 샵용
#   bash ios_age.sh demoshop07 demoshop08
# 샵마다: 버전 화면에서 [심사에 추가] → (연령 등급 때문에 막힌 경우만) 앱 정보 → 연령 등급 [편집] → 7단계까지
#         모든 질문을 '아니요/없음' 으로 답 → 계산된 등급이 4+ 인지 확인 → [저장] → 버전 화면으로 돌아가 [심사에 추가] 클릭
# 예상과 다르면 그 탭에서 멈추고 다음 샵으로 (⚠) :
#   · 막힌 이유가 연령 등급 말고 다른 것 · 질문 화면이 예상(1~7단계, 아니요/없음 라디오)과 다름
#   · 계산된 등급이 4+ 아님  (이미 '예/드문/빈번' 으로 저장된 답은 없음으로 바꾸고 출력/결과에 남김 — 쇼핑몰 앱 전제)
# ⛔ [심사를 위해 제출] / [심사에 제출] 은 어디에서도 누르지 않음 → 직접 (제출 초안 화면까지만)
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
# 이 단계의 질문을 모두 '아니요(false) / 없음(NONE)' 으로. 이미 예/드문/빈번 이 체크돼 있으면 덮어쓰지 않고 중단 신호
#   → ok:<질문수> | keep:<이미 답한 질문명> | odd:<이상한 질문> | none(질문 없음)
ANSJS=$(cat <<JS
(()=>{
  const d=$DLG, all=[...d.querySelectorAll('input[type=radio]')].filter(r=>r.name);
  if(!all.length) return 'none';
  const was=all.filter(r=>r.checked&&r.name!=='advertising'&&['true','INFREQUENT','FREQUENT'].includes(r.value)).map(r=>r.name+'='+r.value);
  const bad=all.find(r=>!['true','false','NONE','INFREQUENT','FREQUENT'].includes(r.value)); if(bad) return 'odd:'+bad.name+'='+bad.value;
  const names=[...new Set(all.map(r=>r.name))];
  for(const nm of names){ if(nm==='advertising'){ const yes=all.find(r=>r.name===nm&&r.value==='true'); if(!yes) return 'odd:'+nm; if(!yes.checked) yes.click(); continue; } const no=all.find(r=>r.name===nm&&(r.value==='false'||r.value==='NONE')); if(!no) return 'odd:'+nm; if(!no.checked) no.click(); }
  const un=names.find(nm=>!all.some(r=>r.name===nm&&r.checked)); if(un) return 'odd:미선택 '+un;
  return 'ok:'+names.length+(was.length?':바꿈 '+was.join(','):'');
})()
JS
)
BTN() { echo "[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='$1'&&!b.disabled).pop()"; }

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
  VURL="https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight"
  IURL="https://appstoreconnect.apple.com/apps/$APPID/distribution/info"
  T=$(newtab "$VURL")

  # ① 버전 화면 → [심사에 추가] 시도
  if ! waitjs "$T" "location.pathname.includes('/version/')&&/iOS 앱\\s*버전/.test(document.body.innerText)" 45; then
    echo "  ⚠ 버전 화면이 안 열림(로그인/권한 화면?)"; rec "⚠" "$NAME" "버전 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 3
  if [ "$(tjs "$T" "document.body.innerText.includes('제출 초안')&&![...document.querySelectorAll('button')].some(b=>b.innerText.trim()==='심사에 추가')")" = true ]; then
    echo "  ✅ 이미 [심사에 추가] 된 제출 초안이 있음 → 건너뜀 (제출만 직접)"; rec "✅" "$NAME" "이미 제출 초안 상태 — 탭에서 직접 [심사를 위해 제출]"; continue; fi
  if [ "$(tjs "$T" "/심사 대기 중|심사 중|심사를 위해 제출됨|App Store 배포 준비/.test(document.body.innerText)&&![...document.querySelectorAll('button')].some(b=>b.innerText.trim()==='심사에 추가')")" = true ]; then
    echo "  ℹ 이미 심사 대기/제출된 버전 (심사에 추가 버튼 없음) → 건너뜀"; rec "ℹ" "$NAME" "이미 심사 대기 중 또는 제출됨 — 할 일 없음"; continue; fi
  if ! waitjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가'); return !!b&&!b.disabled})()" 20; then
    echo "  ⚠ [심사에 추가] 버튼이 없거나 꺼져 있음"; rec "⚠" "$NAME" "[심사에 추가] 버튼 없음/꺼짐 — 이 탭에서 확인(빌드·저장 먼저?)"; continue; fi
  tjs "$T" "[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가').click();1" >/dev/null; sleep 4
  ST=$(tjs "$T" "(()=>{const h=[...document.querySelectorAll('a,button')].find(e=>(e.innerText||'').trim()==='앱 정보로 이동'); if(h){ let e=h; for(let k=0;k<4&&e.parentElement;k++) e=e.parentElement; const rest=(e.innerText||'').replace('심사에 추가할 수 없음','').replace('심사 절차를 시작하려면 아래의 항목이 필요합니다.','').replace('필수 연령 등급 관련 질문에 답변해야 합니다.','').replace('앱 정보로 이동','').replace(/\\s+/g,' ').trim(); const hasAge=(e.innerText||'').includes('연령 등급'); if(hasAge) return rest===''?'age':'age+'+rest.slice(0,120); return 'blocked:'+rest.slice(0,120)} if(document.body.innerText.includes('제출 초안')) return 'draft'; return 'unknown'})()")
  case "$ST" in
    draft) echo "  ✅ 이미 연령 등급 통과 — [심사에 추가] 완료(제출 초안)"; rec "✅" "$NAME" "[심사에 추가] 완료 — 제출 초안에서 직접 [심사를 위해 제출]"; continue ;;
    age) echo "  ℹ 연령 등급 질문 때문에 막힘 → 답변 진행" ;;
    age+*) EXTRA="${ST#age+}"; echo "  ℹ 연령 등급 질문 때문에 막힘 → 답변 진행 (이 화면에는 다른 필수 항목도 있음: $EXTRA — 연령 등급만 처리하고, 나머지는 직접 해야 함)" ;;
    blocked:*) echo "  ⚠ 연령 등급은 문제가 아니고, 다른 필수 항목 때문에 [심사에 추가] 가 막힘: ${ST#blocked:}"; rec "⚠" "$NAME" "심사에 추가 불가 — 다른 이유: ${ST#blocked:}"; continue ;;
    *) echo "  ⚠ [심사에 추가] 후 화면을 알 수 없음"; rec "⚠" "$NAME" "[심사에 추가] 후 예상 밖 화면 — 이 탭에서 확인"; continue ;;
  esac

  # ② 앱 정보 → 연령 등급 [편집]
  tjs "$T" "location.href='$IURL';1" >/dev/null
  if ! waitjs "$T" "location.pathname.endsWith('/distribution/info')&&document.body.innerText.includes('앱 연령 등급')" 40; then
    echo "  ⚠ 앱 정보 화면이 안 열림"; rec "⚠" "$NAME" "앱 정보 화면이 안 열림"; continue; fi
  sleep 2
  OPEN=$(tjs "$T" "(()=>{const h=[...document.querySelectorAll('*')].find(e=>e.children.length===0&&e.innerText&&e.innerText.trim()==='앱 연령 등급'); let e=h; for(let k=0;k<6&&e;k++){e=e.parentElement; const b=[...e.querySelectorAll('button,a')].find(x=>x.innerText.trim()==='편집'); if(b){b.click(); return 'ok'}} return 'none'})()")
  if [ "$OPEN" != ok ] || ! waitjs "$T" "/1단계/.test(($DLG).innerText)" 10; then
    echo "  ⚠ 연령 등급 [편집] 창이 안 열림"; rec "⚠" "$NAME" "연령 등급 [편집] 창이 안 열림 — 이 탭에서 직접"; continue; fi

  # ③ 1~6단계: 모두 아니요/없음 → [다음]
  FAILWHY=""; CHGALL=""
  for N in 1 2 3 4 5 6; do
    SL=$(tjs "$T" "$STEPJS")
    if [[ "$SL" != "$N"단계* ]]; then FAILWHY="${N}단계 화면이 아님('$SL')"; break; fi
    A=$(tjs "$T" "$ANSJS")
    case "$A" in
      ok:*) ;;
      *) FAILWHY="${N}단계 질문이 예상과 다름($A)"; break ;;
    esac
    IFS=: read -r _ CNT CHG <<<"$A"; echo "  ✅ $SL — 아니요/없음 (${CNT}개)"; [ -n "$CHG" ] && { echo "     ↳ 이미 저장돼 있던 답을 없음으로 바꿈: ${CHG#바꿈 }"; CHGALL="$CHGALL ${CHG#바꿈 }"; }
    if [ "$(tjs "$T" "(()=>{const b=$(BTN 다음); if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then FAILWHY="${N}단계 [다음] 이 안 켜짐"; break; fi
    sleep 2
  done
  if [ -n "$FAILWHY" ]; then echo "  ⚠ $FAILWHY — 이 탭에서 멈춤"; rec "⚠" "$NAME" "연령 등급 $FAILWHY — 저장 안 함, 이 탭(편집 창)에서 직접"; continue; fi

  # ④ 7단계: 계산된 등급 4+ 확인 → [저장]
  SL=$(tjs "$T" "$STEPJS")
  RATE=$(tjs "$T" "(()=>{const t=$DLG.innerText.replace(/\s+/g,' '); const m=t.match(/계산된 등급 .*?(\d+\+)/); return m?m[1]:''})()")
  if [[ "$SL" != 7단계* ]]; then echo "  ⚠ 7단계 화면이 아님('$SL')"; rec "⚠" "$NAME" "7단계 화면이 아님 — 이 탭에서 확인(저장 안 함)"; continue; fi
  if [ "$RATE" != "4+" ]; then echo "  ⚠ 계산된 등급이 '$RATE' (예상 4+)"; rec "⚠" "$NAME" "계산된 연령 등급 '$RATE' — 4+ 가 아니라 저장 안 함, 직접 확인"; continue; fi
  echo "  ✅ 7단계 — 계산된 등급 4+"
  if [ "$(tjs "$T" "(()=>{const b=$(BTN 저장); if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
    echo "  ⚠ 7단계 [저장] 이 안 켜짐"; rec "⚠" "$NAME" "연령 등급 [저장] 이 안 켜짐 — 이 탭에서 직접"; continue; fi
  if ! waitjs "$T" "!document.querySelector('[role=dialog]')||!/7단계/.test(document.querySelector('[role=dialog]').innerText)" 20; then
    echo "  ⚠ 저장 후 창이 안 닫힘"; rec "⚠" "$NAME" "연령 등급 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  echo "  ✅ 연령 등급 저장"; sleep 2

  # ⑤ 버전 화면으로 돌아가 [심사에 추가]
  tjs "$T" "location.href='$VURL';1" >/dev/null
  if ! waitjs "$T" "location.pathname.includes('/version/')&&(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가'); return !!b&&!b.disabled})()" 45; then
    echo "  ⚠ 버전 화면에서 [심사에 추가] 가 안 켜짐"; rec "⚠" "$NAME" "연령 등급은 저장했으나 [심사에 추가] 가 안 켜짐 — 이 탭에서 확인"; continue; fi
  tjs "$T" "[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가').click();1" >/dev/null; sleep 3
  if waitjs "$T" "document.body.innerText.includes('제출 초안')" 20; then
    echo "  ✅ [심사에 추가] 완료 — 제출 초안 (제출은 안 누름)"; rec "✅" "$NAME" "연령 등급 저장 + [심사에 추가] 완료${CHGALL:+ (기존 답 변경:$CHGALL)} — 제출 초안에서 직접 [심사를 위해 제출]"
  else
    echo "  ⚠ [심사에 추가] 후 제출 초안 화면이 안 보임"; rec "⚠" "$NAME" "연령 등급은 저장했으나 [심사에 추가] 결과 확인 안 됨 — 이 탭에서 확인"
  fi
done

OK=0; WARN=0; FAIL=0; INFO=0; DONE=(); RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플연령등급_결과_$STAMP.md"
{ echo "# 애플 연령 등급 + 심사에 추가 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
  echo "| 결과 | 샵 | shop_id | 사유 / 다음 할 일 |"; echo "|---|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do
  IFS='|' read -r ic nm id why <<<"$r"
  case "$ic" in ✅) OK=$((OK+1)); DONE+=("$id");; ⚠) WARN=$((WARN+1)); RERUN+=("$id");; ℹ) INFO=$((INFO+1));; *) FAIL=$((FAIL+1));; esac
  printf ' %s %s (%s) — %s\n' "$ic" "$nm" "$id" "$why"
  echo "| $ic | $nm | \`$id\` | $why |" >> "$REPORT"
done
echo; echo " ✅ 성공 $OK · ℹ 할 일 없음 $INFO · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL   (총 ${#ROWS[@]})"
{ echo; echo "**✅ 성공 $OK · ℹ 할 일 없음 $INFO · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL** (총 ${#ROWS[@]})"; } >> "$REPORT"
echo " 📄 결과 파일: $REPORT"
NEXT() {
  echo "──────── 다음에 할 일 ────────"
  [ ${#DONE[@]} -gt 0 ] && echo " [제출] ✅ 샵(${DONE[*]}) 탭에서 '제출 초안' 의 ★ [심사를 위해 제출] (직접)"
  [ ${#RERUN[@]} -gt 0 ] && echo " [다시] ⚠ 샵은 원인 확인 후:  bash mobile-deploy-scripts/ios_age.sh ${RERUN[*]}"
  echo " ⛔ 스크립트는 심사를 위해 제출을 누르지 않았음"
  echo "────────────────────────────────────────"
}
NEXT
{ echo; echo "## 다음에 할 일"; echo '```'; NEXT; echo '```'; } >> "$REPORT"
