#!/bin/bash
# 애플 신규 앱 버전 정보 입력 (크롬 자동) — 앱 세팅 가이드 97·100쪽 (45·48·49번)
#   bash ios_new_info.sh demoshop01=https://www.example.com demoshop14=https://www.example.com
# 샵마다 iOS 앱 버전 화면에서 (비어 있는 칸만 채움 → 다시 돌려도 안전):
#   설명(Description)   = 설명 폴더의 '<CONSOLE_LISTING_PREFIX>…(shop_id)' 폴더 txt 의 '상세 설명' (검색 키워드 앞까지)
#   키워드(Keywords)    = 같은 txt 의 '검색키워드' (100자 넘으면 채우지 않고 ⚠)
#   지원 URL · 마케팅 URL = 대표 도메인
#   버전(Version)       = 프로젝트 Info.plist 의 버전 (첫 버전 10.0)
#   저작권(Copyright)   = "<올해> <CONSOLE_COPYRIGHT_HOLDER>"  (이미 적힌 값을 바꾸려면 COPYRIGHT="2026 Example Co." 로 실행)
#   App Store 버전 출시 = 수동으로 버전 출시 → [저장]
# 이 스크립트가 하지 않는 것 (직접):
#   · 스크린샷 업로드(44번) · 빌드 선택(46번: 업로드·처리 끝난 뒤)
#   · 로그인 정보(쇼핑몰 테스트 아이디/비밀번호) · 연락처 · 메모(47번) — 정보가 있어야 함
#   · [심사에 추가] / [심사를 위해 제출]
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬 (비밀번호·인증은 입력하지 않음)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
[ -n "${COPYRIGHT+x}" ] && COPYRIGHT_SET=1   # 직접 지정하면 이미 적힌 값도 덮어씀
COPYRIGHT=${COPYRIGHT:-$(date +%Y) $CONSOLE_COPYRIGHT_HOLDER}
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
b64() { printf '%s' "$1" | base64 | tr -d '\n'; }
# 빈 칸에만 입력 (React 입력창은 insertText 로 넣어야 저장이 켜짐)  $1=selector  $2=base64(UTF-8)  $3=force(1이면 덮어씀)
FILL() { echo "(()=>{const e=document.querySelector('$1'); if(!e) return 'none'; if(e.value&&'$3'!=='1') return 'has'; const t=new TextDecoder().decode(Uint8Array.from(atob('$2'),c=>c.charCodeAt(0))); e.focus(); e.select(); document.execCommand('delete'); document.execCommand('insertText',false,t); e.blur(); return e.value===t?'ok':'diff'})()"; }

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

  # txt 에서 설명 · 키워드 읽기
  TXT=$(ls "$CONSOLE_LISTING_DIR"/"$CONSOLE_LISTING_PREFIX"*"($S)"*/*.txt 2>/dev/null | head -1)
  if [ -z "$TXT" ]; then echo "  ⚠ 설명 폴더에서 '$CONSOLE_LISTING_PREFIX…($S)' 폴더의 txt 를 못 찾음"; rec "⚠" "$NAME" "설명 txt 를 못 찾음 — 설명 폴더 '$CONSOLE_LISTING_PREFIX…($S)' 폴더 확인"; continue; fi
  DESC=$(python3 -I - "$TXT" <<'PYEOF'
import re,sys
t=open(sys.argv[1],encoding="utf-8").read().replace("\r\n","\n")
m=re.search(r"(?:앱 )?상세 ?설명\s*:?\s*\n",t)
body=t[m.end():] if m else ""
k=re.search(r"\n\s*(?:\d+\.\s*)?검색\s*키워드[^\n]*\n",body)
print((body[:k.start()] if k else body).strip(),end="")
PYEOF
)
  KEYW=$(python3 -I - "$TXT" <<'PYEOF'
import re,sys
t=open(sys.argv[1],encoding="utf-8").read().replace("\r\n","\n")
k=re.search(r"\n\s*(?:\d+\.\s*)?검색\s*키워드[^\n]*\n(.*)",t,re.S)
print((k.group(1).strip().split("\n")[0].strip() if k else ""),end="")
PYEOF
)
  VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$OUT/new_$S/$S/ios/Runner/Info.plist" 2>/dev/null)
  [ -z "$DESC" ] && { echo "  ⚠ txt 에서 상세 설명을 못 읽음"; rec "⚠" "$NAME" "txt 에서 상세 설명을 못 읽음: $TXT"; continue; }
  echo "  · 설명 ${#DESC}자 · 키워드 ${#KEYW}자 · 버전 ${VER:-?} · txt: $(basename "$TXT")"

  T=$(newtab "https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight")
  if ! waitjs "$T" "!!document.querySelector('textarea[name=description]')" 50; then
    echo "  ⚠ 버전 화면이 안 열림(로그인/권한 화면?)"; rec "⚠" "$NAME" "iOS 앱 버전 화면이 안 열림 — 로그인 확인"; continue; fi
  sleep 3
  NOTE=""; FAIL=""
  r=$(tjs "$T" "$(FILL 'textarea[name=description]' "$(b64 "$DESC")")"); [[ "$r" == ok || "$r" == has ]] || FAIL="설명 입력 실패($r)"
  if [ -z "$FAIL" ]; then
    if [ ${#KEYW} -eq 0 ]; then NOTE="$NOTE 키워드 없음;"
    elif [ ${#KEYW} -gt 100 ]; then NOTE="$NOTE 키워드 ${#KEYW}자(100자 초과)라 안 채움;"
    else r=$(tjs "$T" "$(FILL 'input[name=keywords]' "$(b64 "$KEYW")")"); [[ "$r" == ok || "$r" == has ]] || FAIL="키워드 입력 실패($r)"; fi; fi
  if [ -z "$FAIL" ]; then
    if [ -z "$DOM" ]; then NOTE="$NOTE 도메인을 안 줘서 지원/마케팅 URL 안 채움;"
    else
      r=$(tjs "$T" "$(FILL 'input[name=supportUrl]' "$(b64 "$DOM")")"); [[ "$r" == ok || "$r" == has ]] || FAIL="지원 URL 입력 실패($r)"
      [ -z "$FAIL" ] && { r=$(tjs "$T" "$(FILL 'input[name=marketingUrl]' "$(b64 "$DOM")")"); [[ "$r" == ok || "$r" == has ]] || FAIL="마케팅 URL 입력 실패($r)"; }
    fi; fi
  if [ -z "$FAIL" ] && [ -n "$VER" ]; then r=$(tjs "$T" "$(FILL 'input[name=versionString]' "$(b64 "$VER")" 1)"); [ "$r" = ok ] || FAIL="버전 입력 실패($r)"; fi
  if [ -z "$FAIL" ]; then r=$(tjs "$T" "$(FILL 'input[name=copyright]' "$(b64 "$COPYRIGHT")" ${COPYRIGHT_SET:-0})"); [[ "$r" == ok || "$r" == has ]] || FAIL="저작권 입력 실패($r)"; fi
  # 수동으로 버전 출시
  if [ -z "$FAIL" ]; then
    r=$(tjs "$T" "(()=>{const x=document.querySelector('input[name=releaseType][value=MANUAL]'); if(!x) return 'none'; if(!x.checked) x.click(); return x.checked?'ok':'no'})()"); [ "$r" = ok ] || FAIL="수동 출시 선택 실패($r)"; fi
  if [ -n "$FAIL" ]; then echo "  ⚠ $FAIL — 이 탭에서 멈춤(저장 안 함)"; rec "⚠" "$NAME" "$FAIL — 저장 안 함, 이 탭에서 직접"; continue; fi
  echo "  ✅ 설명·키워드·URL·버전·저작권·수동 출시 입력"
  # 저장 (화면 위)
  sleep 1
  if [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].filter(x=>x.offsetParent&&x.innerText.trim()==='저장'&&!x.disabled)[0]; if(!b) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
    echo "  ⚠ [저장] 이 안 켜짐(이미 같은 값이거나 필수값 문제)"; rec "⚠" "$NAME" "[저장] 이 안 켜짐 — 이 탭에서 확인"; continue; fi
  sleep 5
  # 다시 불러서 저장됐는지
  tjs "$T" "location.reload();1" >/dev/null
  waitjs "$T" "!!document.querySelector('textarea[name=description]')" 50; sleep 3
  CHK=$(tjs "$T" "(()=>{const v=n=>(document.querySelector(n)||{}).value||''; return [v('textarea[name=description]').length>0, v('input[name=supportUrl]')!=='' , v('input[name=versionString]'), v('input[name=copyright]')!=='', !!document.querySelector('input[name=releaseType][value=MANUAL]:checked')].join(',')})()")
  if [[ "$CHK" == true,true,*,true,true ]]; then echo "  ✅ 저장 확인 (버전 ${CHK#*,*,})"; rec "✅" "$NAME" "설명·키워드·URL·버전·저작권·수동 출시 저장${NOTE:+ (※$NOTE)} — 직접: 스크린샷, 빌드 선택, 로그인 정보·연락처·메모"
  else echo "  ⚠ 저장 확인 안 됨($CHK)"; rec "⚠" "$NAME" "저장 확인 안 됨($CHK) — 이 탭에서 확인"; fi
done

OK=0; WARN=0; FAIL=0; DONES=(); RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플신규정보_결과_$STAMP.md"
{ echo "# 애플 신규 앱 버전 정보 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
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
  [ ${#DONES[@]} -gt 0 ] && echo " [직접] ✅ 샵(${DONES[*]}): 스크린샷(44번) · Archive 업로드 후 빌드 선택(46번) · 로그인 정보/연락처/메모(47번) → [저장]"
  [ ${#RERUN[@]} -gt 0 ] && echo " [다시] ⚠ 샵은 원인 확인 후:  bash mobile-deploy-scripts/ios_new_info.sh ${RERUN[*]}=<도메인>"
  echo " ⛔ 스크립트는 [심사에 추가] · 심사 제출을 누르지 않았음"
  echo "────────────────────────────────────────"
}
NEXT
{ echo; echo "## 다음에 할 일"; echo '```'; NEXT; echo '```'; } >> "$REPORT"
