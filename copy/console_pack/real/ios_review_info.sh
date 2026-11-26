#!/bin/bash
# 애플 심사 정보 복사 (크롬 자동) — 앱 세팅 가이드 99쪽(47번) : '로그인 필요' 와 연락처 정보를 다른 샵 것과 똑같이
#   bash ios_review_info.sh demoshop01 demoshop14        (앞의 샵 = 기준, 뒤의 샵들 = 복사 대상)
# 기준 샵의 iOS 앱 버전 화면에서 읽어서 대상 샵에 그대로 입력 → [저장] → 다시 불러서 확인
#   읽는 값 : 로그인 필요(체크 여부) · 이름/성 · 전화번호 · 이메일   (비밀번호·로그인 아이디는 복사하지 않음)
# ⛔ [심사에 추가] / [심사를 위해 제출] 은 누르지 않음
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
[ $# -lt 2 ] && { echo "사용법: bash $0 <기준_shop_id> <대상_shop_id> [더 많은 대상 ...]"; exit 1; }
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
VURL() { echo "https://appstoreconnect.apple.com/apps/$1/distribution/ios/version/inflight"; }
FIELDS="contactFirstName contactLastName contactPhone contactEmail"
READJS='(()=>{const v=n=>{const e=document.querySelector("[name="+n+"]"); return e?e.value:""}; return JSON.stringify({req:!!(document.querySelector("input[name=demoAccountRequired]")||{}).checked,f:v("contactFirstName"),l:v("contactLastName"),p:v("contactPhone"),e:v("contactEmail")})})()'

SRC="$1"; shift
SID=$(appid "$SRC"); [ -z "$SID" ] && { echo "❌ 기준 샵 $SRC 를 CSV 에서 못 찾음"; exit 1; }
echo "══ 기준: $SRC ══"
T=$(newtab "$(VURL "$SID")")
waitjs "$T" "!!document.querySelector('textarea[name=description]')" 50 || { echo "❌ 기준 샵 버전 화면이 안 열림"; exit 1; }
sleep 3
VALS=$(tjs "$T" "$READJS")
REQ=$(python3 -I -c 'import json,sys; print(json.loads(sys.argv[1])["req"])' "$VALS")
if [ "$(python3 -I -c 'import json,sys; d=json.loads(sys.argv[1]); print(all(d[k] for k in "flpe"))' "$VALS")" != True ]; then
  echo "❌ 기준 샵의 연락처 칸이 비어 있음: 이름·성·전화·이메일을 먼저 채워야 복사할 수 있음"; exit 1; fi
REQ_JS=$([ "$REQ" = True ] && echo true || echo false)
echo "  · 로그인 필요: $REQ · 연락처: 이름·전화·이메일을 읽음 (값은 화면에 찍지 않음)"

ROWS=(); STAMP=$(date +%Y%m%d_%H%M); S=""
rec() { ROWS+=("$1|$S|$2"); }
for S in "$@"; do
  echo "══ 대상: $S ══"
  AID=$(appid "$S"); [ -z "$AID" ] && { echo "  ❌ CSV 에서 못 찾음"; rec "❌" "CSV 에 없음"; continue; }
  T=$(newtab "$(VURL "$AID")")
  if ! waitjs "$T" "!!document.querySelector('textarea[name=description]')" 50; then echo "  ⚠ 버전 화면이 안 열림"; rec "⚠" "버전 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 3
  FAIL=""
  # 로그인 필요 체크를 기준과 같게
  r=$(tjs "$T" "(()=>{const x=document.querySelector('input[name=demoAccountRequired]'); if(!x) return 'none'; if(x.checked!==($REQ_JS)) x.click(); return x.checked===($REQ_JS)?'ok':'no'})()")
  [ "$r" = ok ] || FAIL="로그인 필요 체크 맞추기 실패($r)"
  for pair in "contactFirstName:f" "contactLastName:l" "contactPhone:p" "contactEmail:e"; do
    [ -n "$FAIL" ] && break
    n="${pair%%:*}"; k="${pair##*:}"
    val=$(python3 -I -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]],end="")' "$VALS" "$k")
    r=$(tjs "$T" "$(FILL "input[name=$n]" "$(b64 "$val")" 1)"); [ "$r" = ok ] || FAIL="$n 입력 실패($r)"
  done
  if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 저장 안 함"; rec "⚠" "$FAIL — 저장 안 함, 이 탭에서 직접"; continue; fi
  sleep 1
  if [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='저장'&&!x.disabled)[0]; if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
    # 저장이 꺼져 있으면 바꿀 게 없는 것(이미 같은 값) → 지금 값이 기준과 같은지 확인
    if [ "$(python3 -I -c 'import json,sys; print(json.loads(sys.argv[1])==json.loads(sys.argv[2]))' "$VALS" "$(tjs "$T" "$READJS")")" = True ]; then
      echo "  ✅ 이미 기준과 같음 → 건너뜀"; rec "✅" "이미 $SRC 와 동일(로그인 필요 $REQ · 연락처) — 직접: 스크린샷, 빌드 선택"
    else echo "  ⚠ [저장] 이 안 켜짐"; rec "⚠" "[저장] 이 안 켜짐 — 값이 기준과 다름, 필수값 문제 확인"; fi
    continue; fi
  sleep 5
  tjs "$T" "location.reload();1" >/dev/null
  waitjs "$T" "!!document.querySelector('textarea[name=description]')" 50
  # 연락처 칸은 화면이 뜬 뒤 조금 늦게 채워짐 → 값이 보일 때까지 기다림
  waitjs "$T" "((document.querySelector('[name=contactEmail]')||{}).value||'')!==''" 25; sleep 1
  GOT=$(tjs "$T" "$READJS")
  if [ "$(python3 -I -c 'import json,sys; a=json.loads(sys.argv[1]); b=json.loads(sys.argv[2]); print(a==b)' "$VALS" "$GOT")" = True ]; then
    echo "  ✅ 로그인 필요 · 연락처 복사 후 저장 확인"; rec "✅" "로그인 필요 $REQ · 연락처 $SRC 와 동일 — 직접: 스크린샷, 빌드 선택"
  else echo "  ⚠ 저장 확인 안 됨(저장된 값이 기준과 다름)"; rec "⚠" "저장 확인 안 됨 — 이 탭에서 확인"; fi
done

REPORT="$CONSOLE_REPORT_DIR/애플심사정보복사_결과_$STAMP.md"
{ echo "# 애플 심사 정보 복사 결과 ($(date '+%Y-%m-%d %H:%M')) — 기준: $SRC"; echo; echo "| 결과 | shop_id | 내용 |"; echo "|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do IFS='|' read -r ic id why <<<"$r"; printf ' %s %s — %s\n' "$ic" "$id" "$why"; echo "| $ic | \`$id\` | $why |" >> "$REPORT"; done
echo " 📄 결과 파일: $REPORT"
