#!/bin/bash
# 애플 앱 정보 — 기본 카테고리를 '쇼핑' 으로 (크롬 자동) — 앱 세팅 가이드 (앱 정보 > 카테고리)
#   bash ios_category.sh demoshop01 demoshop14
# 샵마다 앱 정보 화면에서 기본 카테고리가 쇼핑이 아니면 쇼핑으로 바꾸고 [저장] → 다시 불러서 확인 (이미 쇼핑이면 건너뜀)
# ⛔ [심사에 추가] / [심사를 위해 제출] 은 누르지 않음
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬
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
b64() { printf '%s' "$1" | base64 | tr -d '\n'; }
# 빈 칸에만 입력 (React 입력창은 insertText 로 넣어야 저장이 켜짐)  $1=selector  $2=base64(UTF-8)  $3=force(1이면 덮어씀)
FILL() { echo "(()=>{const e=document.querySelector('$1'); if(!e) return 'none'; if(e.value&&'$3'!=='1') return 'has'; const t=new TextDecoder().decode(Uint8Array.from(atob('$2'),c=>c.charCodeAt(0))); e.focus(); e.select(); document.execCommand('delete'); document.execCommand('insertText',false,t); e.blur(); return e.value===t?'ok':'diff'})()"; }

appid() { python3 -I - "$CSV" "$1" <<'PYEOF'
import csv,sys,re
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        m=re.search(r"/apps/(\d+)/",r["App Store 링크"]); print(m.group(1) if m else ""); break
PYEOF
}
ROWS=(); STAMP=$(date +%Y%m%d_%H%M); S=""
rec() { ROWS+=("$1|$S|$2"); }
for S in "$@"; do
  echo "══ $S ══"
  AID=$(appid "$S"); [ -z "$AID" ] && { echo "  ❌ CSV 에서 못 찾음"; rec "❌" "CSV 에 없음"; continue; }
  T=$(newtab "https://appstoreconnect.apple.com/apps/$AID/distribution/info")
  if ! waitjs "$T" "!!document.querySelector('select[name=primaryCategory]')" 50; then echo "  ⚠ 앱 정보 화면이 안 열림"; rec "⚠" "앱 정보 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 2
  CUR=$(tjs "$T" "document.querySelector('select[name=primaryCategory]').value")
  if [ "$CUR" = ${CONSOLE_IOS_CATEGORY} ]; then echo "  ✅ 기본 카테고리 이미 쇼핑 → 건너뜀"; rec "✅" "이미 쇼핑"; continue; fi
  # 이미 다른 카테고리가 골라져 있으면 덮어쓰지 않고 멈춤 (비어 있을 때만 채움)
  if [ -n "$CUR" ]; then echo "  ⚠ 이미 '$CUR' 로 돼 있음 → 건드리지 않음"; rec "⚠" "기본 카테고리가 이미 $CUR — 바꿀지 직접 판단"; continue; fi
  tjs "$T" "(()=>{const s=document.querySelector('select[name=primaryCategory]'); Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype,'value').set.call(s,'${CONSOLE_IOS_CATEGORY}'); s.dispatchEvent(new Event('change',{bubbles:true})); return s.value})()" >/dev/null; sleep 1
  if [ "$(tjs "$T" "document.querySelector('select[name=primaryCategory]').value")" != ${CONSOLE_IOS_CATEGORY} ]; then echo "  ⚠ 쇼핑 선택 실패"; rec "⚠" "쇼핑 선택 실패 — 이 탭에서 직접"; continue; fi
  if [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='저장'&&!x.disabled)[0]; if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
    echo "  ⚠ [저장] 이 안 켜짐"; rec "⚠" "[저장] 이 안 켜짐 — 이 탭에서 직접"; continue; fi
  sleep 5
  tjs "$T" "location.reload();1" >/dev/null
  waitjs "$T" "!!document.querySelector('select[name=primaryCategory]')" 50
  waitjs "$T" "document.querySelector('select[name=primaryCategory]').value==='${CONSOLE_IOS_CATEGORY}'" 25   # 값은 화면이 뜬 뒤 늦게 채워짐
  if [ "$(tjs "$T" "document.querySelector('select[name=primaryCategory]').value")" = ${CONSOLE_IOS_CATEGORY} ]; then echo "  ✅ 기본 카테고리 쇼핑 저장 확인"; rec "✅" "기본 카테고리 쇼핑 저장"; else echo "  ⚠ 저장 확인 안 됨"; rec "⚠" "저장 확인 안 됨 — 이 탭에서 확인"; fi
done
REPORT="$CONSOLE_REPORT_DIR/애플카테고리_결과_$STAMP.md"
{ echo "# 애플 기본 카테고리(쇼핑) 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo; echo "| 결과 | shop_id | 내용 |"; echo "|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do IFS='|' read -r ic id why <<<"$r"; printf ' %s %s — %s\n' "$ic" "$id" "$why"; echo "| $ic | \`$id\` | $why |" >> "$REPORT"; done
echo " 📄 결과 파일: $REPORT"
