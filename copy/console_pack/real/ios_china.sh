#!/bin/bash
# 애플 '앱 규정 준수' 중국 본토 질문 2개를 [아니요] 로 저장 (크롬 자동)
#   bash ios_china.sh demoshop12              ← 먼저 1개만 돌려 보기
#   bash ios_china.sh demoshop12 demoshop13 ...
# 왜: 2026-11 부터 앱 버전 화면에 "중국 본토 배포에 필요한 보안 평가 / AIGC 서비스 신고" 가 떠서 [심사에 추가] 가 막힘 (신규 앱은 즉시 제출 요구)
# 샵마다: 앱 규정 준수 화면(/distribution/compliance) → '정보가 누락됨' 인 중국 본토 행의 [정보 추가]
#         → 질문이 아래 2개일 때만 [아니요] 선택 후 [저장]
#            · 앱에 중국 본토에서 보안 평가가 필요한 기능이 포함되어 있습니까?
#            · 앱은 중국 본토에서 AIGC 서비스를 제공합니까?
#         → 다른 질문이 뜨면 건드리지 않고 닫은 뒤 ⚠ (직접). 이미 입력된 행은 그대로 둠. 저장 뒤 '정보가 누락됨' 이 남았는지 다시 확인
# ⛔ ICP 비안·디지털 서비스법·의료기기 신고 등 다른 항목은 건드리지 않음. [심사에 추가]/[제출] 도 누르지 않음 → 직접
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

# 아직 '정보가 누락됨' 인 중국 본토 행의 [정보 추가] 를 눌러 → started:<행 이름> | none
OPENJS="(()=>{const bs=[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='정보 추가'); for(const b of bs){let e=b; for(let k=0;k<6&&e.parentElement;k++){e=e.parentElement; const t=e.innerText||''; if(/정보가 누락됨/.test(t)){ if(/중국 본토/.test(t)&&t.length<300){ b.click(); return 'started:'+t.replace(/\\s+/g,' ').slice(0,40);} break; }}} return 'none'})()"
# 열린 창(질문)을 읽어 → ok:<질문 종류> (아니요 선택·저장 클릭함) | unknown:<창 글자> | off(저장 안 켜짐)
ANSJS="(()=>{const no=document.querySelector('input[type=radio][value=NO]'); if(!no) return 'nodialog'; let d=no; for(let k=0;k<12&&d.parentElement;k++){d=d.parentElement; if(/저장/.test(d.innerText)&&d.querySelectorAll('input[type=radio]').length===2) break;} const t=d.innerText.replace(/\\s+/g,' '); let kind=''; if(/보안 평가가 필요한 기능이 포함/.test(t)) kind='보안 평가'; else if(/AIGC 서비스를 제공합니까/.test(t)) kind='AIGC'; if(!kind) return 'unknown:'+t.slice(0,80); const lb=no.closest('label')||[...d.querySelectorAll('label')].find(l=>l.htmlFor===no.id); (lb||no).click(); return 'sel:'+kind+':'+(no.checked?'checked':'unchecked')})()"
# 선택 뒤 [저장] 이 켜졌으면 클릭 → ok | off
SAVEJS="(()=>{const no=document.querySelector('input[type=radio][value=NO]'); if(!no) return 'nodialog'; let d=no; for(let k=0;k<12&&d.parentElement;k++){d=d.parentElement; if(/저장/.test(d.innerText)&&d.querySelectorAll('input[type=radio]').length===2) break;} const sv=[...d.querySelectorAll('button')].find(b=>b.innerText.trim()==='저장'); if(!sv||sv.disabled) return 'off'; sv.click(); return 'ok'})()"
LEFTJS="[...document.body.innerText.replace(/\\s+/g,' ').matchAll(/(보안 평가|AI 생성 또는 합성 콘텐츠) 중국 본토 (.*?)(?= 편집| 정보 추가)/g)].map(m=>m[1]+'='+m[2]).join(', ')"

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
  T=$(newtab "https://appstoreconnect.apple.com/apps/$APPID/distribution/compliance")
  if ! waitjs "$T" "location.pathname.endsWith('/distribution/compliance')&&document.body.innerText.includes('앱 규정 준수')&&document.body.innerText.includes('중국 본토')" 45; then
    echo "  ⚠ 앱 규정 준수 화면이 안 열림(로그인/권한?)"; rec "⚠" "$NAME" "앱 규정 준수 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 2
  DONE=""; BAD=""
  for _ in 1 2 3; do
    O=$(tjs "$T" "$OPENJS")
    case "$O" in started:*) ;; *) break;; esac
    if ! waitjs "$T" "!!document.querySelector('input[type=radio][value=NO]')" 20; then BAD="질문 창이 안 열림"; break; fi
    sleep 1
    A=$(tjs "$T" "$ANSJS")
    case "$A" in
      sel:*) KIND="${A#sel:}"; KIND="${KIND%%:*}"; sleep 1
             if [ "$(tjs "$T" "$SAVEJS")" != ok ]; then BAD="$KIND: [아니요] 를 골라도 [저장] 이 안 켜짐(선택 상태 ${A##*:})"; break; fi
             DONE="$DONE $KIND"; echo "  ✅ $KIND → [아니요] 저장"
             waitjs "$T" "!document.querySelector('input[type=radio][value=NO]')" 20 || { BAD="$KIND 저장 뒤에도 창이 안 닫힘"; break; }; sleep 2 ;;
      unknown:*) BAD="모르는 질문이라 안 건드림: ${A#unknown:}"; break ;;
      *) BAD="질문 창 읽기 실패($A)"; break ;;
    esac
  done
  LEFT=$(tjs "$T" "$LEFTJS")
  if [ -n "$BAD" ]; then echo "  ⚠ $BAD"; rec "⚠" "$NAME" "$BAD — 이 탭에서 직접 (현재: $LEFT)"
  elif [[ "$LEFT" == *누락* ]]; then echo "  ⚠ 아직 정보가 누락됨: $LEFT"; rec "⚠" "$NAME" "저장 뒤에도 누락 표시 남음: $LEFT"
  elif [ -z "$DONE" ]; then echo "  ✅ 처리할 것 없음(이미 입력됨): $LEFT"; rec "✅" "$NAME" "이미 입력돼 있음 — 바꾼 것 없음 ($LEFT)"
  else echo "  ✅ 저장 완료: $LEFT"; rec "✅" "$NAME" "중국 본토 질문 ${DONE# } → 아니요 저장 ($LEFT)"; fi
done

OK=0; WARN=0; FAIL=0; RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플중국규정_결과_$STAMP.md"
{ echo "# 애플 앱 규정 준수(중국 본토) 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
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
[ ${#RERUN[@]} -gt 0 ] && echo " ↪ 직접 확인할 샵: ${RERUN[*]}"
[ "$WARN" -eq 0 ] && [ "$FAIL" -eq 0 ] && chrome_close_window "$W"   # 모두 ✅ 이면 작업 창을 닫음 (⚠ 가 있으면 확인용으로 남김)
