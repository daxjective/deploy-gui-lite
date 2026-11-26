#!/bin/bash
# 애플 앱 개인정보 + 가격 + 사용 가능 국가 (크롬 자동) — 앱 세팅 가이드 76~95쪽
#   bash ios_privacy_price.sh demoshop01=https://www.example.com demoshop14=https://www.example.com
# 샵마다 (이미 된 단계는 건너뜀 → 다시 돌려도 안전):
#   ① App Privacy : 데이터 수집 '예' → 기기 ID → 사용 목적(타사 광고·기타 목적) → 신원 연결 '아니요' → 추적 '예' → [저장]
#                   개인정보 처리방침 URL = <도메인><CONSOLE_PRIVACY_PATH>  (도메인을 안 주면 이 단계만 ⚠)
#   ② 가격 및 사용 가능 여부 : 기준 국가 대한민국(KRW) · 가격 ₩0.00 → [확인]
#   ③ 앱 사용 가능 여부 : 모든 국가 또는 지역 → [확인]
# 앱 ID 는 최종_전체187행.csv 의 'App Store 링크' 에서 찾음 (없으면 ❌)
# 예상과 다르면 그 탭에서 멈추고 다음 샵으로 (⚠). 결과는 console_reports/ 에 md 로 저장
# ⛔ 눌러서는 안 되는 것: [게시](App Privacy), [심사에 추가], [심사를 위해 제출] — 어디에서도 누르지 않음 → 직접
# ※ 스크린샷 업로드(PPT 96쪽~) 는 파일 선택창이 필요해서 포함하지 않음
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬 (비밀번호·인증은 입력하지 않음)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
[ $# -eq 0 ] && { echo "사용법: bash $0 <shop_id>=<https://대표도메인> [더 많은 shop_id=도메인 ...]"; exit 1; }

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

DLG="document.querySelector('[role=dialog]')"
# 창(다이얼로그) 안의 버튼 클릭 → ok | off(없거나 꺼짐)
DBTN() { echo "(()=>{const b=[...($DLG||document).querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='$1'&&!x.disabled).pop(); if(!b) return 'off'; b.click(); return 'ok'})()"; }
# 창이 열려 있고 특정 입력(name)이 있나
HASIN() { echo "!!($DLG&&$DLG.querySelector('input[name=$1]'))"; }
# 라디오/체크박스 선택 → 선택됐으면 true   $1=name  $2=value(없으면 체크박스)
PICK() { if [ -n "$2" ]; then echo "(()=>{const r=$DLG.querySelector('input[name=$1][value=$2]'); if(!r) return 'none'; if(!r.checked) r.click(); return r.checked})()"
         else echo "(()=>{const c=$DLG.querySelector('input[name=$1]'); if(!c) return 'none'; if(!c.checked) c.click(); return c.checked})()"; fi; }

# 쉘 따옴표 문제를 피하려고 복잡한 JS 는 작은따옴표 변수로
HASURL='(()=>{const t=document.body.innerText; const i=t.indexOf("개인정보 처리방침 URL"); return /https?:[/][/]/.test(t.slice(i,i+120))})()'
BASEBTN='(()=>{const d=document.querySelector("[role=dialog]"); const b=[...d.querySelectorAll("button")].find(x=>/[(](USD|KRW)[)]$/.test(x.innerText.trim())); if(!b) return "none"; b.click(); return "ok"})()'
PAGEHAS() { echo "document.body.innerText.includes('$1')"; }

ROWS=(); STAMP=$(date +%Y%m%d_%H%M)
rec() { ROWS+=("$1|$2|$S|$3"); }
for ARG in "$@"; do
  S="${ARG%%=*}"; DOM=""; [[ "$ARG" == *=* ]] && DOM="${ARG#*=}"; DOM="${DOM%/}"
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
  BASE="https://appstoreconnect.apple.com/apps/$APPID/distribution"
  DONE=""; WHY=""
  T=$(newtab "$BASE/privacy")

  # ─────────── ① App Privacy ───────────
  if ! waitjs "$T" "location.pathname.endsWith('/privacy')&&document.body.innerText.includes('개인정보 처리방침')" 45; then
    echo "  ⚠ 개인정보 화면이 안 열림(로그인/권한 화면?)"; rec "⚠" "$NAME" "개인정보 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 3
  if [ "$(tjs "$T" "$(PAGEHAS '기기 ID 설정')")" = true ] && [ "$(tjs "$T" "$(PAGEHAS '추적 목적으로 사용됨')")" != true ]; then
    : # 기기 ID 는 골랐으나 사용 목적 설정이 안 끝난 상태 → 아래에서 이어서 진행
  fi
  if [ "$(tjs "$T" "$(PAGEHAS '추적 목적으로 사용됨')")" = true ]; then
    echo "  ✅ ① 데이터 유형(기기 ID) 이미 설정됨 → 건너뜀"
  else
    # 데이터 수집 질문 (시작하기 또는 데이터 유형 편집)
    OPEN=$(tjs "$T" "(()=>{let b=[...document.querySelectorAll('button')].find(x=>x.offsetParent&&x.innerText.trim()==='시작하기'); if(!b){const h=[...document.querySelectorAll('*')].find(e=>e.children.length===0&&e.innerText&&e.innerText.trim()==='데이터 유형'); let e=h; for(let k=0;k<5&&e&&!b;k++){e=e.parentElement; b=e&&[...e.querySelectorAll('button,a')].find(x=>x.innerText.trim()==='편집')}} if(!b) return 'none'; b.click(); return 'ok'})()")
    if [ "$OPEN" != ok ] || ! waitjs "$T" "$(HASIN isAnyDataCollected)" 10; then
      echo "  ⚠ 데이터 수집 질문 창이 안 열림"; rec "⚠" "$NAME" "App Privacy [시작하기] 창이 안 열림 — 이 탭에서 직접"; continue; fi
    FAIL=""
    [ "$(tjs "$T" "$(PICK isAnyDataCollected true)")" = true ] || FAIL="수집 '예' 선택 실패"
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="[다음] 이 안 켜짐"; sleep 2; }
    [ -z "$FAIL" ] && { waitjs "$T" "$(HASIN DEVICE_ID)" 10 || FAIL="데이터 유형 목록이 안 열림"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(PICK DEVICE_ID)")" = true ] || FAIL="기기 ID 체크 실패"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 저장)")" = ok ] || FAIL="데이터 유형 [저장] 이 안 켜짐"; sleep 3; }
    # '추가 설정 필요' → [승인]
    [ -z "$FAIL" ] && { tjs "$T" "$(DBTN 승인)" >/dev/null; sleep 3; }
    if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 이 탭에서 멈춤"; rec "⚠" "$NAME" "App Privacy: $FAIL — 이 탭에서 직접"; continue; fi
    # 기기 ID 설정 (사용 목적 → 연결 → 추적)
    tjs "$T" "(()=>{const e=[...document.querySelectorAll('*')].find(x=>x.children.length===0&&x.innerText&&x.innerText.trim()==='기기 ID 설정'); if(!e) return 'none'; e.click(); return 'ok'})()" >/dev/null
    if ! waitjs "$T" "$(HASIN THIRD_PARTY_ADVERTISING)" 10; then
      echo "  ⚠ 기기 ID 사용 목적 창이 안 열림"; rec "⚠" "$NAME" "기기 ID 설정 창이 안 열림 — 이 탭에서 직접"; continue; fi
    [ "$(tjs "$T" "$(PICK THIRD_PARTY_ADVERTISING)")" = true ] || FAIL="타사 광고 체크 실패"
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(PICK OTHER_PURPOSES)")" = true ] || FAIL="기타 목적 체크 실패"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="사용 목적 [다음] 이 안 켜짐"; sleep 2; }
    [ -z "$FAIL" ] && { waitjs "$T" "$(HASIN isLinked)" 10 || FAIL="신원 연결 질문이 안 열림"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(PICK isLinked false)")" = true ] || FAIL="신원 연결 '아니요' 선택 실패"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="신원 연결 [다음] 이 안 켜짐"; sleep 2; }
    # 설명 화면 2개 → 추적 질문 (다음을 눌러 isTracked 가 나올 때까지)
    if [ -z "$FAIL" ]; then
      for _ in 1 2 3; do
        [ "$(tjs "$T" "$(HASIN isTracked)")" = true ] && break
        [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || { FAIL="추적 안내 [다음] 이 안 켜짐"; break; }; sleep 2
      done
      [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(HASIN isTracked)")" = true ] || FAIL="추적 질문이 안 열림"; }
    fi
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(PICK isTracked true)")" = true ] || FAIL="추적 '예' 선택 실패"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 저장)")" = ok ] || FAIL="추적 [저장] 이 안 켜짐"; sleep 4; }
    if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 이 탭에서 멈춤"; rec "⚠" "$NAME" "App Privacy: $FAIL — 이 탭(창)에서 직접"; continue; fi
    if waitjs "$T" "$(PAGEHAS '추적 목적으로 사용됨')" 15; then echo "  ✅ ① 기기 ID · 타사 광고/기타 목적 · 연결 안 됨 · 추적 함 저장"; else
      echo "  ⚠ 저장 후 '추적 목적으로 사용됨' 이 안 보임"; rec "⚠" "$NAME" "App Privacy 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  fi
  # 개인정보 처리방침 URL
  if [ "$(tjs "$T" "$HASURL")" = true ]; then
    echo "  ✅ ① 개인정보 처리방침 URL 이미 있음 → 건너뜀"
  elif [ -z "$DOM" ]; then
    echo "  ⚠ 도메인을 안 줘서 개인정보 처리방침 URL 은 건너뜀"; WHY="개인정보 처리방침 URL 비어 있음(도메인 안 줌)"
  else
    URL="$DOM${CONSOLE_PRIVACY_PATH}"
    OP=$(tjs "$T" "(()=>{const h=[...document.querySelectorAll('*')].find(e=>e.children.length===0&&e.innerText&&e.innerText.trim()==='개인정보 처리방침'); let e=h; for(let k=0;k<6&&e;k++){e=e.parentElement; const b=e&&[...e.querySelectorAll('button,a')].find(x=>x.innerText.trim()==='편집'); if(b){b.click(); return 'ok'}} return 'none'})()")
    if [ "$OP" != ok ] || ! waitjs "$T" "$(HASIN privacyPolicyUrl)" 10; then
      echo "  ⚠ 개인정보 처리방침 [편집] 창이 안 열림"; rec "⚠" "$NAME" "개인정보 처리방침 [편집] 창이 안 열림 — 이 탭에서 직접(URL: $URL)"; continue; fi
    # React 입력창은 value 만 바꾸면 저장이 안 켜짐 → 실제 타이핑처럼 insertText
    tjs "$T" "(()=>{const i=$DLG.querySelector('input[name=privacyPolicyUrl]'); i.focus(); i.select(); document.execCommand('delete'); document.execCommand('insertText',false,'$URL'); i.blur(); return i.value})()" >/dev/null; sleep 1
    if [ "$(tjs "$T" "$(DBTN 저장)")" != ok ]; then echo "  ⚠ URL 입력 후 [저장] 이 안 켜짐"; rec "⚠" "$NAME" "개인정보 처리방침 URL 입력 후 [저장] 이 안 켜짐 — 이 탭에서 직접(URL: $URL)"; continue; fi
    if waitjs "$T" "!$DLG&&document.body.innerText.includes('$URL')" 15; then echo "  ✅ ① 개인정보 처리방침 URL: $URL"; else
      echo "  ⚠ URL 저장 확인 안 됨"; rec "⚠" "$NAME" "개인정보 처리방침 URL 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  fi
  DONE="개인정보"

  # ─────────── ② 가격 ───────────
  tjs "$T" "location.href='$BASE/pricing';1" >/dev/null
  if ! waitjs "$T" "location.pathname.endsWith('/pricing')&&document.body.innerText.includes('앱 사용 가능 여부')" 45; then
    echo "  ⚠ 가격 및 사용 가능 여부 화면이 안 열림"; rec "⚠" "$NAME" "개인정보까지 완료 — 가격 화면이 안 열림"; continue; fi
  sleep 3
  if [ "$(tjs "$T" "[...document.querySelectorAll('button')].some(x=>x.offsetParent&&x.innerText.trim()==='가격 추가')")" != true ]; then
    echo "  ✅ ② 가격 이미 설정됨 → 건너뜀"
  else
    FAIL=""
    tjs "$T" "[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='가격 추가').click();1" >/dev/null
    waitjs "$T" "!!($DLG&&$DLG.querySelector('input[name=baseTerritoryId]'))" 10 || FAIL="가격 창이 안 열림"
    # 기준 국가 드롭다운 → 대한민국(KRW)
    [ -z "$FAIL" ] && { tjs "$T" "$BASEBTN" >/dev/null; sleep 2
      [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(e=>e.parentElement&&e.parentElement.getAttribute('role')==='menuitem'&&e.innerText.trim()==='대한민국(KRW)'); if(!b) return 'none'; b.click(); return 'ok'})()")" = ok ] || FAIL="기준 국가 '대한민국(KRW)' 를 못 찾음"; sleep 1; }
    # 가격 드롭다운 → ₩0.00
    [ -z "$FAIL" ] && { tjs "$T" "(()=>{const b=[...$DLG.querySelectorAll('button')].find(x=>x.innerText.trim()==='선택'); if(!b) return 'none'; b.click(); return 'ok'})()" >/dev/null; sleep 2
      [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(e=>e.parentElement&&e.parentElement.getAttribute('role')==='menuitem'&&e.innerText.trim()==='₩0.00'); if(!b) return 'none'; b.click(); return 'ok'})()")" = ok ] || FAIL="가격 '₩0.00' 을 못 찾음"; sleep 1; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "(()=>{const i=$DLG.querySelector('input[name=baseTerritoryId]'); return i.value==='KOR'})()")" = true ] || FAIL="기준 국가가 KOR 이 아님"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="가격 [다음] 이 안 켜짐"; sleep 3; }   # → 국가별 가격
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="국가별 가격 [다음] 이 안 켜짐"; sleep 3; }  # → 앱 가격 확인
    [ -z "$FAIL" ] && { waitjs "$T" "/앱 가격 확인/.test(($DLG||document.body).innerText)" 10 || FAIL="'앱 가격 확인' 화면이 아님"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 확인)")" = ok ] || FAIL="가격 [확인] 이 안 켜짐"; sleep 4; }
    if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 이 탭에서 멈춤"; rec "⚠" "$NAME" "가격: $FAIL — 이 탭(창)에서 직접(대한민국 ₩0.00)"; continue; fi
    if waitjs "$T" "!$DLG&&![...document.querySelectorAll('button')].some(x=>x.offsetParent&&x.innerText.trim()==='가격 추가')" 15; then echo "  ✅ ② 가격 대한민국(KRW) ₩0.00"; else
      echo "  ⚠ 가격 저장 확인 안 됨"; rec "⚠" "$NAME" "가격 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  fi
  DONE="$DONE·가격"

  # ─────────── ③ 앱 사용 가능 여부 ───────────
  if [ "$(tjs "$T" "[...document.querySelectorAll('button')].some(x=>x.offsetParent&&x.innerText.trim()==='사용 가능 여부 설정')")" != true ]; then
    echo "  ✅ ③ 사용 가능 여부 이미 설정됨 → 건너뜀"
  else
    FAIL=""
    tjs "$T" "[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='사용 가능 여부 설정').click();1" >/dev/null
    waitjs "$T" "!!($DLG&&$DLG.querySelector('input[value=SETUP_ALL]'))" 10 || FAIL="사용 가능 여부 창이 안 열림"
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "(()=>{const r=$DLG.querySelector('input[value=SETUP_ALL]'); if(!r.checked) r.click(); return r.checked})()")" = true ] || FAIL="'모든 국가 또는 지역' 선택 실패"; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 다음)")" = ok ] || FAIL="[다음] 이 안 켜짐"; sleep 3; }
    [ -z "$FAIL" ] && { [ "$(tjs "$T" "$(DBTN 확인)")" = ok ] || FAIL="[확인] 이 안 켜짐"; sleep 4; }
    if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 이 탭에서 멈춤"; rec "⚠" "$NAME" "사용 가능 여부: $FAIL — 이 탭(창)에서 직접(모든 국가)"; continue; fi
    if waitjs "$T" "!$DLG" 15; then echo "  ✅ ③ 모든 국가 또는 지역(175개)"; else
      echo "  ⚠ 사용 가능 여부 저장 확인 안 됨"; rec "⚠" "$NAME" "사용 가능 여부 저장 확인 안 됨 — 이 탭에서 확인"; continue; fi
  fi
  DONE="$DONE·국가"

  # ─────────── ④ 볼륨 구매 할인 체크 해제 (PPT 95쪽: 41~42번) ───────────
  #   '공개' 아래 "볼륨 구매시 Apple School Manager 에서 할인 가격 제공" = input[name=educationDiscountType] → 체크 해제 → 화면 위 [저장]
  tjs "$T" "location.href='$BASE/pricing';1" >/dev/null
  if ! waitjs "$T" "location.pathname.endsWith('/pricing')&&!!document.querySelector('input[name=educationDiscountType]')" 45; then
    echo "  ⚠ 볼륨 구매 할인 체크박스를 못 찾음"; rec "⚠" "$NAME" "개인정보·가격·국가 완료 — 볼륨 구매 할인 체크박스를 못 찾음 → 직접 체크 해제 후 [저장](PPT 95쪽)"; continue; fi
  sleep 2
  if [ "$(tjs "$T" "document.querySelector('input[name=educationDiscountType]').checked")" = true ]; then
    tjs "$T" "document.querySelector('input[name=educationDiscountType]').click();1" >/dev/null; sleep 1
    if [ "$(tjs "$T" "document.querySelector('input[name=educationDiscountType]').checked")" = true ]; then
      echo "  ⚠ 볼륨 구매 할인 체크가 안 풀림"; rec "⚠" "$NAME" "볼륨 구매 할인 체크 해제 실패 → 직접(PPT 95쪽)"; continue; fi
    if [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='저장'&&!x.disabled)[0]; if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
      echo "  ⚠ 체크 해제 후 [저장] 이 안 켜짐"; rec "⚠" "$NAME" "볼륨 구매 할인 체크 해제 후 [저장] 이 안 켜짐 → 직접(PPT 95쪽)"; continue; fi
    sleep 4
    # 저장됐는지: 화면을 다시 불러서 체크가 꺼져 있어야 함
    tjs "$T" "location.href='$BASE/pricing';1" >/dev/null
    waitjs "$T" "location.pathname.endsWith('/pricing')&&!!document.querySelector('input[name=educationDiscountType]')" 45; sleep 2
    if [ "$(tjs "$T" "document.querySelector('input[name=educationDiscountType]').checked")" = false ]; then echo "  ✅ ④ 볼륨 구매 할인 체크 해제 + 저장"; else
      echo "  ⚠ 저장 후에도 체크가 켜져 있음"; rec "⚠" "$NAME" "볼륨 구매 할인 저장 확인 안 됨 → 직접(PPT 95쪽)"; continue; fi
  else
    echo "  ✅ ④ 볼륨 구매 할인 이미 체크 해제됨 → 건너뜀"
  fi
  DONE="$DONE·볼륨할인"
  rec "✅" "$NAME" "개인정보·가격·국가 완료${WHY:+ (※ $WHY)} — 직접: App Privacy [게시], 스크린샷, 심사 제출"
done

OK=0; WARN=0; FAIL=0; DONES=(); RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플개인정보가격_결과_$STAMP.md"
{ echo "# 애플 개인정보 + 가격 + 국가 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
  echo "| 결과 | 샵 | shop_id | 사유 / 다음 할 일 |"; echo "|---|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do
  IFS='|' read -r ic nm id why <<<"$r"
  case "$ic" in ✅) OK=$((OK+1)); DONES+=("$id");; ⚠) WARN=$((WARN+1)); RERUN+=("$id");; *) FAIL=$((FAIL+1));; esac
  printf ' %s %s (%s) — %s\n' "$ic" "$nm" "$id" "$why"
  echo "| $ic | $nm | \`$id\` | $why |" >> "$REPORT"
done
echo; echo " ✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL   (총 ${#ROWS[@]})"
{ echo; echo "**✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL** (총 ${#ROWS[@]})"; } >> "$REPORT"
echo " 📄 결과 파일: $REPORT"
NEXT() {
  echo "──────── 다음에 할 일 ────────"
  [ ${#DONES[@]} -gt 0 ] && echo " [직접] ✅ 샵(${DONES[*]}): App Privacy 화면 [게시] · iOS 앱 버전 화면에서 스크린샷/설명 → [심사에 추가]"
  [ ${#RERUN[@]} -gt 0 ] && echo " [다시] ⚠ 샵은 원인 확인 후:  bash mobile-deploy-scripts/ios_privacy_price.sh ${RERUN[*]}=<도메인>"
  echo " ⛔ 스크립트는 [게시] · 심사 제출을 누르지 않았음"
  echo "────────────────────────────────────────"
}
NEXT
{ echo; echo "## 다음에 할 일"; echo '```'; NEXT; echo '```'; } >> "$REPORT"
