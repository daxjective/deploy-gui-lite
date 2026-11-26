#!/bin/bash
# 구글 플레이 신규 앱 설정 (크롬 자동) — 앱 세팅 가이드 108~145쪽
#   bash play_setup.sh <shop_id> <https://대표도메인> <업체이메일> <업체전화(+82…)>
#   예) bash play_setup.sh demoshop14 https://www.example.com demo@example.com +821000000000
# 전제: 플레이 콘솔 개발자 계정(계정 이름 = 앱 이름)에 앱이 이미 만들어져 있음 (앱 만들기·약관 동의는 직접)
#       콘텐츠 등급 이메일은 CONTENT_EMAIL (기본 CONSOLE_CONTENT_EMAIL)
# 하는 일 (같은 화면을 다시 열어 저장 → 다시 돌려도 안전):
#   ① 앱 콘텐츠 선언: 개인정보처리방침(도메인<CONSOLE_PRIVACY_PATH>) · 광고 아니요 · 앱 액세스 제한 없음 · 콘텐츠 등급(전체이용가) ·
#      타겟층 13세 이상 · 데이터 보안 수집 안 함 · 광고 ID 예(광고/마케팅) · 정부 앱 아니요 · 금융 기능 기타(PG사를 통한 실물 결제) · 건강 없음
#   ② 스토어 설정: 앱/쇼핑 · 연락처(이메일·전화·웹사이트) · 외부 마케팅 해제
#   ③ 스토어 등록정보: 앱 이름 · 간단한 설명 · 자세한 설명 (설명 폴더 '<CONSOLE_LISTING_PREFIX>…(shop_id)' 폴더 txt) → 임시보관함에 저장
# ⛔ 하지 않는 것(직접): 아이콘·그래픽·스크린샷 업로드 · 국가 선택 · aab 업로드 · [검토를 위해 변경사항 전송]
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + 플레이 콘솔 개발자 계정에 로그인된 크롬 (구글 계정 번호는 PLAY_U 로 지정, 기본 CONSOLE_PLAY_USER_INDEX)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
[ $# -lt 4 ] && { echo "사용법: bash $0 <shop_id> <https://도메인> <업체이메일> <업체전화>"; exit 1; }
S="$1"; DOM="${2%/}"; EMAIL="$3"; PHONE="$4"
PLAY_U=${PLAY_U:-$CONSOLE_PLAY_USER_INDEX}; CONTENT_EMAIL=${CONTENT_EMAIL:-$CONSOLE_CONTENT_EMAIL}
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

NAME=$(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]: print(r["app_name(최종)"],end=""); break
PYEOF
)
[ -z "$NAME" ] && { echo "❌ CSV 에서 $S 를 못 찾음"; exit 1; }
TXT=$(ls "$CONSOLE_LISTING_DIR"/"$CONSOLE_LISTING_PREFIX"*"($S)"*/*.txt 2>/dev/null | head -1)
[ -z "$TXT" ] && { echo "❌ 설명 폴더의 '$CONSOLE_LISTING_PREFIX…($S)' 폴더 txt 를 못 찾음"; exit 1; }
SHORT=$(python3 -I - "$TXT" <<'PYEOF'
import re,sys
t=open(sys.argv[1],encoding="utf-8").read().replace("\r\n","\n")
m=re.search(r"(?:앱 )?요약\s*설명\s*:\s*(.+)",t) or re.search(r"1\)\s*요약설명\s*\n(.+)",t)
print(m.group(1).strip(),end="") if m else None
PYEOF
)
DESC=$(python3 -I - "$TXT" <<'PYEOF'
import re,sys
t=open(sys.argv[1],encoding="utf-8").read().replace("\r\n","\n")
m=re.search(r"(?:앱 )?상세 ?설명\s*:?\s*\n",t); body=t[m.end():] if m else ""
k=re.search(r"\n\s*(?:\d+\.\s*)?검색\s*키워드[^\n]*\n",body)
print((body[:k.start()] if k else body).strip(),end="")
PYEOF
)
[ -z "$SHORT" ] || [ -z "$DESC" ] && { echo "❌ txt 에서 간단한 설명/상세 설명을 못 읽음: $TXT"; exit 1; }

# ── 개발자 계정(이름=앱 이름) → 앱 찾기 ──
T=$(newtab "https://play.google.com/console/u/$PLAY_U/developers")
waitjs "$T" "document.querySelectorAll('developer-item').length>0" 40 || { echo "❌ 개발자 계정 목록이 안 열림(로그인 확인)"; exit 1; }
CLK=$(tjs "$T" "(()=>{const n=$(printf '%s' "$NAME" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'); const e=[...document.querySelectorAll('developer-item')].find(x=>x.innerText.trim()===n); if(!e) return 'none'; e.click(); return 'ok'})()")
[ "$CLK" = ok ] || { echo "❌ 개발자 계정 '$NAME' 을 못 찾음"; exit 1; }
waitjs "$T" "/developers\/\d+\/home/.test(location.pathname)" 30; sleep 6
DEV=$(tjs "$T" "location.pathname.match(/developers\/(\d+)/)[1]")
APPPATH=$(tjs "$T" "(()=>{const a=[...document.querySelectorAll('a')].find(a=>/\/app\/\d+\/app-dashboard/.test(a.href)); return a?a.href.match(/app\/(\d+)/)[1]:''})()")
[ -z "$APPPATH" ] && { echo "❌ 계정 '$NAME'($DEV) 안에 앱이 없음 → 앱 만들기부터 직접"; exit 1; }
B="https://play.google.com/console/u/$PLAY_U/developers/$DEV/app/$APPPATH"
echo "══ $S · $NAME ══  계정 $DEV · 앱 $APPPATH"

ROWS=(); rec() { ROWS+=("$1|$2|$3"); }
GO() { tjs "$T" "location.href='$B/$1';1" >/dev/null; sleep 9; }
RADIO() { echo "(()=>{const lab=e=>(e.closest('label')||e.parentElement.parentElement).innerText.trim(); const r=[...document.querySelectorAll('input[type=radio]')].find(e=>lab(e).startsWith('$1')); if(!r) return 'none'; r.click(); return r.checked})()"; }
CHECK() { echo "(()=>{const lab=e=>(e.closest('label')||e.parentElement.parentElement).innerText.trim(); const c=[...document.querySelectorAll('input[type=checkbox]')].find(e=>lab(e).startsWith('$1')); if(!c) return 'none'; if(!c.checked) c.click(); return c.checked})()"; }
BTN() { echo "(()=>{const b=[...document.querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='$1'&&!x.disabled)[0]; if(!b) return 'off'; b.click(); return 'ok'})()"; }
TOAST='/변경사항이 저장되었습니다/.test(document.body.innerText)'
TYPE() { echo "(()=>{const e=$1; if(!e) return 'none'; e.focus(); e.select(); document.execCommand('delete'); document.execCommand('insertText',false,'$2'); e.dispatchEvent(new Event('input',{bubbles:true})); e.dispatchEvent(new Event('change',{bubbles:true})); e.blur(); return e.value})()"; }
SAVE() {  # 저장 누르고 저장 문구가 뜰 때까지
  [ "$(tjs "$T" "$(BTN 저장)")" = ok ] || return 1
  waitjs "$T" "$TOAST" 15; }
step() { # $1=이름  나머지: 실패 시 ⚠
  if [ "$2" = ok ]; then echo "  ✅ $1"; rec "✅" "$1" ""; else echo "  ⚠ $1 — $2"; rec "⚠" "$1" "$2"; fi; }

# ① 개인정보처리방침
GO app-content/privacy-policy
tjs "$T" "$(TYPE "[...document.querySelectorAll('input[type=text]')].filter(e=>e.offsetParent)[0]" "$DOM${CONSOLE_PRIVACY_PATH}")" >/dev/null
SAVE && step "개인정보처리방침 $DOM${CONSOLE_PRIVACY_PATH}" ok || step "개인정보처리방침" "저장 안 됨 — 이 화면에서 직접"
# ② 광고 아니요
GO app-content/ads-declaration
tjs "$T" "$(RADIO '아니요')" >/dev/null; SAVE && step "광고: 아니요" ok || step "광고" "저장 안 됨"
# ③ 로그인 세부정보(앱 액세스)
GO app-content/testing-credentials
tjs "$T" "$(RADIO '아니요')" >/dev/null; SAVE && step "앱 액세스: 제한 없음" ok || step "앱 액세스" "저장 안 됨"
# ④ 콘텐츠 등급
GO app-content/content-rating-overview
if [ "$(tjs "$T" "[...document.querySelectorAll('button')].some(b=>b.offsetParent&&b.innerText.trim()==='설문지 시작')")" = true ]; then
  tjs "$T" "$(BTN 설문지\ 시작)" >/dev/null; sleep 6
  tjs "$T" "$(TYPE "document.querySelector('input[type=email],input[type=text]')" "$CONTENT_EMAIL")" >/dev/null
  tjs "$T" "$(RADIO '다른 모든 앱 유형')" >/dev/null
  tjs "$T" "(()=>{const c=document.querySelector('input[type=checkbox]'); if(!c.checked) c.click(); return c.checked})()" >/dev/null
  tjs "$T" "$(BTN 다음)" >/dev/null; sleep 6
  # 모든 질문 '아니요'(두 번째 라디오)
  tjs "$T" "(()=>{const r=[...document.querySelectorAll('input[type=radio]')]; for(const nm of [...new Set(r.map(e=>e.name))]){const g=r.filter(e=>e.name===nm); if(g[1]&&!g[1].checked) g[1].click();} return r.filter(e=>e.checked).length})()" >/dev/null; sleep 1
  tjs "$T" "$(BTN 저장)" >/dev/null; waitjs "$T" "[...document.querySelectorAll('button')].some(b=>b.offsetParent&&b.innerText.trim()==='다음'&&!b.disabled)" 20
  tjs "$T" "$(BTN 다음)" >/dev/null; sleep 6
  if [ "$(tjs "$T" "/요약/.test(document.body.innerText)&&/3세 이상|전체이용가/.test(document.body.innerText)")" = true ]; then
    SAVE; waitjs "$T" "/applied=true|완료됨/.test(location.href+document.body.innerText)" 15 && step "콘텐츠 등급: 전체이용가(3+)" ok || step "콘텐츠 등급" "저장 확인 안 됨"
  else step "콘텐츠 등급" "요약 화면이 안 열림 — 이 화면에서 직접"; fi
else step "콘텐츠 등급(이미 제출됨)" ok; fi
# ⑤ 타겟층
GO app-content/target-audience-content
for L in '13~15세' '16~17세' '만 18세 이상'; do tjs "$T" "$(CHECK "$L")" >/dev/null; done
tjs "$T" "$(BTN 다음)" >/dev/null; sleep 5
SAVE && step "타겟층: 13세 이상" ok || step "타겟층" "저장 안 됨 — 이 화면에서 직접"
# ⑥ 데이터 보안
GO app-content/data-privacy-security
tjs "$T" "$(BTN 다음)" >/dev/null; sleep 5
tjs "$T" "(()=>{const lab=e=>(e.closest('label')||e.parentElement.parentElement).innerText.trim(); const r=[...document.querySelectorAll('input[type=radio]')].find(e=>lab(e)==='아니요'); if(!r) return 'none'; r.click(); return r.checked})()" >/dev/null; sleep 1
tjs "$T" "$(BTN 다음)" >/dev/null; sleep 5
SAVE && step "데이터 보안: 수집·공유 안 함" ok || step "데이터 보안" "저장 안 됨 — 이 화면에서 직접"
# ⑦ 광고 ID
GO app-content/ad-id-declaration
tjs "$T" "$(RADIO '예')" >/dev/null; sleep 2; tjs "$T" "$(CHECK '광고 또는 마케팅')" >/dev/null
SAVE && step "광고 ID: 예(광고 또는 마케팅)" ok || step "광고 ID" "저장 안 됨"
# ⑧ 정부 앱
GO app-content/government-apps
tjs "$T" "$(RADIO '아니요')" >/dev/null; SAVE && step "정부 앱: 아니요" ok || step "정부 앱" "저장 안 됨"
# ⑨ 금융 기능
GO app-content/finance
tjs "$T" "$(CHECK '기타')" >/dev/null; sleep 2
tjs "$T" "$(TYPE "[...document.querySelectorAll('input[type=text]')].find(e=>e.offsetParent&&(e.getAttribute('aria-label')||'').includes('기타 금융 기능'))" "PG사를 통한 실물 결제")" >/dev/null
tjs "$T" "$(BTN 다음)" >/dev/null; sleep 5
SAVE && step "금융 기능: 기타(PG사를 통한 실물 결제)" ok || step "금융 기능" "저장 안 됨"
# ⑩ 건강
GO app-content/health
tjs "$T" "$(CHECK '앱에 건강 기능이 없음')" >/dev/null
tjs "$T" "$(BTN 다음)" >/dev/null; sleep 5
SAVE && step "건강: 기능 없음" ok || step "건강" "저장 안 됨"
# 앱 콘텐츠 전체 확인
GO app-content/overview
if [ "$(tjs "$T" "/모두 확인했습니다/.test(document.body.innerText)")" = true ]; then echo "  ✅ 앱 콘텐츠 선언 전부 '조치됨'"; rec "✅" "앱 콘텐츠 선언 전부 조치됨" ""; else
  echo "  ⚠ 앱 콘텐츠에 아직 주의 필요 선언이 남음"; rec "⚠" "앱 콘텐츠 확인" "주의 필요 선언이 남음 — 앱 콘텐츠 화면 확인"; fi

# ② 스토어 설정
GO store-settings
tjs "$T" "[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='수정')[0].click();1" >/dev/null; sleep 4
tjs "$T" "(()=>{const d=[...document.querySelectorAll('div[role=button]')].filter(e=>e.offsetParent&&/^(선택되지 않음|쇼핑)/.test((e.innerText||'').trim())); if(!d.length) return 'none'; d[0].click(); return 'ok'})()" >/dev/null; sleep 2   # 드롭다운은 div[role=button] 을 눌러야 열림
tjs "$T" "(()=>{const o=[...document.querySelectorAll('[role=option],material-select-item,li')].find(e=>e.offsetParent&&e.innerText.trim()==='쇼핑'); if(!o) return 'none'; o.click(); return 'ok'})()" >/dev/null; sleep 2
if [ "$(tjs "$T" "$(BTN 저장)")" = ok ]; then sleep 4; else true; fi
GO store-settings
[ "$(tjs "$T" "document.body.innerText.replace(/\n+/g,' | ').includes('카테고리 | 쇼핑')")" = true ] && step "카테고리: 앱/쇼핑" ok || step "카테고리" "쇼핑이 안 보임 — 이 화면에서 직접"
tjs "$T" "[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='수정')[1].click();1" >/dev/null; sleep 4
tjs "$T" "(()=>{const t=[...document.querySelectorAll('input[type=text]')].filter(e=>e.offsetParent); const set=(e,v)=>{e.focus(); e.select(); document.execCommand('insertText',false,v); e.dispatchEvent(new Event('input',{bubbles:true})); e.dispatchEvent(new Event('change',{bubbles:true})); e.blur(); return e.value}; return [set(t[0],'$EMAIL'),set(t[1],'$PHONE'),set(t[2],'$DOM')].join('|')})()" >/dev/null; sleep 2
tjs "$T" "$(BTN 저장)" >/dev/null; sleep 5
GO store-settings
if [ "$(tjs "$T" "document.body.innerText.replace(/\n+/g,' | ').includes('이메일 주소 | $EMAIL | 전화번호 | $PHONE | 웹사이트 | $DOM')")" = true ]; then step "연락처: $EMAIL · $PHONE · $DOM" ok; else step "연락처" "저장 확인 안 됨 — 이 화면에서 직접"; fi
tjs "$T" "(()=>{const c=[...document.querySelectorAll('input[type=checkbox]')].find(e=>((e.closest('label')||e.parentElement.parentElement).innerText||'').includes('Google Play 외부에서 앱 광고')); if(c&&c.checked) c.click(); return c?c.checked:'none'})()" >/dev/null; sleep 4
GO store-settings
[ "$(tjs "$T" "(()=>{const c=[...document.querySelectorAll('input[type=checkbox]')].find(e=>((e.closest('label')||e.parentElement.parentElement).innerText||'').includes('Google Play 외부에서 앱 광고')); return c&&!c.checked})()")" = true ] && step "외부 마케팅: 해제" ok || step "외부 마케팅" "해제 확인 안 됨"

# ③ 스토어 등록정보 텍스트
GO store-listings
tjs "$T" "[...document.querySelectorAll('button,a')].find(b=>b.offsetParent&&b.innerText.trim()==='기본 스토어 등록정보 만들기')?.click();1" >/dev/null; sleep 8
if waitjs "$T" "location.pathname.includes('store-listings/default/edit')&&!!document.querySelector('textarea')" 20; then
  SB=$(printf '%s' "$SHORT" | base64 | tr -d '\n'); DB=$(printf '%s' "$DESC" | base64 | tr -d '\n')
  R=$(tjs "$T" "(()=>{const dec=b=>new TextDecoder().decode(Uint8Array.from(atob(b),c=>c.charCodeAt(0))); const ins=(e,v)=>{e.focus(); e.select(); document.execCommand('delete'); document.execCommand('insertText',false,v); e.dispatchEvent(new Event('input',{bubbles:true})); e.blur(); return e.value.length}; const t=[...document.querySelectorAll('input[type=text]')].filter(e=>e.offsetParent); const nm=t[0]; ins(nm,$(printf '%s' "$NAME" | python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))')); return ins(t[1],dec('$SB'))+'|'+ins(document.querySelector('textarea'),dec('$DB'))})()")
  tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(b=>b.offsetParent&&/임시보관함에 저장/.test(b.innerText)&&!b.disabled); if(!b) return 'none'; b.click(); return 'ok'})()" >/dev/null; sleep 5
  [ "$(tjs "$T" "$TOAST")" = true ] && step "스토어 등록정보: 이름·간단한 설명(${R%%|*}자)·자세한 설명(${R##*|}자) 임시저장" ok || step "스토어 등록정보" "임시저장 확인 안 됨 — 이 화면에서 직접"
else step "스토어 등록정보" "편집 화면이 안 열림 — 직접"; fi

REPORT="$CONSOLE_REPORT_DIR/구글플레이설정_결과_${S}_$(date +%Y%m%d_%H%M).md"
{ echo "# 구글 플레이 설정 결과 — $S ($NAME) $(date '+%Y-%m-%d %H:%M')"; echo; echo "- 계정 $DEV · 앱 $APPPATH"; echo; echo "| 결과 | 항목 | 비고 |"; echo "|---|---|---|"; } > "$REPORT"
OK=0; WARN=0
for r in "${ROWS[@]}"; do IFS='|' read -r ic nm why <<<"$r"; echo "| $ic | $nm | $why |" >> "$REPORT"; [ "$ic" = ✅ ] && OK=$((OK+1)) || WARN=$((WARN+1)); done
echo; echo " ✅ $OK · ⚠ $WARN   📄 $REPORT"
echo " [직접] 아이콘·그래픽 이미지·스크린샷 업로드 → 국가 선택 · aab 업로드 · 출시명/노트 → [검토를 위해 변경사항 전송]"
{ echo; echo "**✅ $OK · ⚠ $WARN**"; echo; echo "직접: 아이콘·그래픽 이미지·스크린샷 업로드, 국가 선택, aab 업로드, 출시명/노트, [검토를 위해 변경사항 전송]"; } >> "$REPORT"
