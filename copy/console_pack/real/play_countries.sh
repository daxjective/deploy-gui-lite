#!/bin/bash
# 구글 플레이 국가/지역 — 프로덕션 트랙에 '모든 국가/지역' 추가 (PPT 147~149쪽 : 국가 및 지역 선택 → 모든 국가 체크 → 저장)
#   bash play_countries.sh demoshop01 demoshop14        (shop_id 여러 개 가능, 이미 선택돼 있으면 건너뜀)
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + 플레이 콘솔 개발자 계정에 로그인된 크롬 (구글 계정 번호는 PLAY_U, 기본 CONSOLE_PLAY_USER_INDEX)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
[ $# -eq 0 ] && { echo "사용법: bash $0 <shop_id> [더 많은 shop_id ...]"; exit 1; }
PLAY_U=${PLAY_U:-$CONSOLE_PLAY_USER_INDEX}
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
b64() { printf '%s' "$1" | base64 | tr -d '\n'; }
# 빈 칸에만 입력 (React 입력창은 insertText 로 넣어야 저장이 켜짐)  $1=selector  $2=base64(UTF-8)  $3=force(1이면 덮어씀)
FILL() { echo "(()=>{const e=document.querySelector('$1'); if(!e) return 'none'; if(e.value&&'$3'!=='1') return 'has'; const t=new TextDecoder().decode(Uint8Array.from(atob('$2'),c=>c.charCodeAt(0))); e.focus(); e.select(); document.execCommand('delete'); document.execCommand('insertText',false,t); e.blur(); return e.value===t?'ok':'diff'})()"; }

for S in "$@"; do
NAME=$(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]: print(r["app_name(최종)"],end=""); break
PYEOF
)
[ -z "$NAME" ] && { echo "❌ $S: CSV 에서 못 찾음"; continue; }
# ── 개발자 계정(이름=앱 이름) → 앱 찾기 ──
T=$(newtab "https://play.google.com/console/u/$PLAY_U/developers")
waitjs "$T" "document.querySelectorAll('developer-item').length>0" 40 || { echo "❌ 개발자 계정 목록이 안 열림(로그인 확인)"; continue; }
CLK=$(tjs "$T" "(()=>{const n=$(printf '%s' "$NAME" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'); const e=[...document.querySelectorAll('developer-item')].find(x=>x.innerText.trim()===n); if(!e) return 'none'; e.click(); return 'ok'})()")
[ "$CLK" = ok ] || { echo "❌ 개발자 계정 '$NAME' 을 못 찾음"; continue; }
waitjs "$T" "/developers\/\d+\/home/.test(location.pathname)" 30; sleep 6
DEV=$(tjs "$T" "location.pathname.match(/developers\/(\d+)/)[1]")
APPPATH=$(tjs "$T" "(()=>{const a=[...document.querySelectorAll('a')].find(a=>/\/app\/\d+\/app-dashboard/.test(a.href)); return a?a.href.match(/app\/(\d+)/)[1]:''})()")
[ -z "$APPPATH" ] && { echo "❌ 계정 '$NAME'($DEV) 안에 앱이 없음 → 앱 만들기부터 직접"; continue; }
B="https://play.google.com/console/u/$PLAY_U/developers/$DEV/app/$APPPATH"
echo "══ $S · $NAME ══  계정 $DEV · 앱 $APPPATH"


GO() { tjs "$T" "location.href='$B/$1';1" >/dev/null; sleep 9; }
GO "tracks/production?tab=countryAvailability"
if [ "$(tjs "$T" "[...document.querySelectorAll('button')].some(b=>b.offsetParent&&b.innerText.trim()==='국가/지역 추가')")" != true ]; then
  echo "  ✅ 국가/지역 이미 선택돼 있음 → 건너뜀"; continue; fi
tjs "$T" "[...document.querySelectorAll('button')].find(b=>b.offsetParent&&b.innerText.trim()==='국가/지역 추가').click();1" >/dev/null
waitjs "$T" "[...document.querySelectorAll('mat-checkbox')].filter(e=>e.offsetParent).length>20" 20 || { echo "  ⚠ 국가 선택 화면이 안 열림"; continue; }
tjs "$T" "(()=>{const f=[...document.querySelectorAll('mat-checkbox')].filter(e=>e.offsetParent)[0]; if(f.getAttribute('aria-checked')!=='true') (f.querySelector('input')||f).click(); return 1})()" >/dev/null; sleep 2
if [ "$(tjs "$T" "[...document.querySelectorAll('mat-checkbox')].filter(e=>e.offsetParent)[0].getAttribute('aria-checked')==='true'")" != true ]; then echo "  ⚠ 전체 선택이 안 됨 — 이 화면에서 직접"; continue; fi
tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(b=>b.offsetParent&&b.innerText.trim()==='저장'&&!b.disabled); if(!b) return 'off'; b.click(); return 'ok'})()" >/dev/null; sleep 6
if waitjs "$T" "(document.body.innerText.match(/타겟팅됨/g)||[]).length>100" 20; then echo "  ✅ 모든 국가/지역 선택·저장"; else echo "  ⚠ 저장 확인 안 됨 — 이 화면에서 확인"; fi
done
