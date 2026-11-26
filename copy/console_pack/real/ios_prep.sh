#!/bin/bash
# 애플 배포 준비(크롬 자동) — shop_id 를 여러 개 나열하면 순서대로 '이 버전의 새로운 기능 · 빌드 선택 · 수출 규정 · 저장'까지 하고 다음 샵으로 넘어감
#   bash ios_prep.sh demoshop05 demoshop06
# 전제: 빌드가 이미 업로드·처리 완료된 상태 ( [A] archive 업로드는 수동 ). '제출 준비 중' 버전이 없으면 [iOS 앱 추가]로 버전을 만든다
# 샵마다: 버전 화면(없으면 새로 생성) → '이 버전의 새로운 기능' 입력(비어 있을 때만) → [빌드 추가] 에서 이번 버전 빌드 선택 → 수출 규정 '해당하지 않음' 저장
#         → 'App Store 버전 출시' 가 '수동으로 버전 출시' 인지 확인(아니면 수동으로 바꿈, RELEASE_FIX=0 이면 바꾸지 않고 ⚠ 만) → [저장]
# 샵마다 새 탭(전용 새 창, 화면 왼쪽 절반)에 남겨 둠
# ⛔ [심사에 추가] / [심사에 제출] 은 어디에서도 누르지 않음 → 직접
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬 (비밀번호·인증은 입력하지 않음)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
NOTE=${NOTE:-$CONSOLE_RELEASE_NOTE}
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
# 페이지 하단 [저장](button) 이 켜져 있으면 클릭 → ok / off(변경 없음)
SAVEJS="(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='저장'); if(!b) return 'nobtn'; if(b.disabled) return 'off'; b.click(); return 'ok'})()"

# 'App Store 버전 출시' 라디오: 수동으로 버전 출시 가 선택돼 있어야 함 (승인 뒤 자동 배포 방지)
#   → manual(이미 수동) | other:<선택된 문구>(수동 아님) | fixed:<원래 문구>(수동으로 바꿈) | failfix:<원래 문구> | none(라디오 못 찾음)
RELJS=$(cat <<'JS'
(()=>{
  const norm=s=>(s||'').replace(/\s+/g,' ').trim();
  const rs=[...document.querySelectorAll('input[type=radio]')].filter(r=>!/^[0-9a-f-]{36}$/.test(r.id)&&r.name!=='encryptionCheck');
  const lab=r=>{let e=r; for(let k=0;k<4&&e;k++){e=e.parentElement; const t=norm(e&&e.innerText); if(t.length>2&&t.length<120) return t;} return '';};
  const it=rs.map(r=>({r,t:lab(r)})).filter(x=>/수동|자동/.test(x.t));
  const man=it.find(x=>/수동/.test(x.t)&&!/자동/.test(x.t));
  if(!man||it.length<2) return 'none';
  if(man.r.checked) return 'manual';
  const cur=it.find(x=>x.r.checked); const old=cur?cur.t:'선택 없음';
  if(__FIX__){ man.r.click(); return (man.r.checked?'fixed:':'failfix:')+old; }
  return 'other:'+old;
})()
JS
)

ROWS=(); NOBUILD=(); STAMP=$(date +%Y%m%d_%H%M)
rec() { ROWS+=("$1|$2|$S|$3"); }   # 아이콘|샵|shop_id|사유
for S in "$@"; do
  IFS='|' read -r NAME LINK CUR < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print("|".join([r["app_name(최종)"],r["App Store 링크"],r["iOS 현재(App Store)"]])); break
PYEOF
)
  APPID=$(echo "$LINK" | sed -n 's|.*/apps/\([0-9]*\)/.*|\1|p')
  if [ -z "$APPID" ]; then echo "❌ $S: CSV 에서 못 찾음 (App Store 링크 없음) → 건너뜀"; NAME="$S"; rec "❌" "$NAME" "CSV 에 없음/App Store 링크 없음"; continue; fi
  PL="$OUT/new_$S/$S/ios/Runner/Info.plist"
  if [ ! -f "$PL" ]; then echo "══ $S · $NAME ══"; echo "  ❌ iOS 프로젝트 없음 → 건너뜀"; rec "❌" "$NAME" "iOS 프로젝트 없음: $PL"; continue; fi
  V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL"); B=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PL")
  VR=${V//./[.]}; BR=${B//./[.]}
  echo "══ $S · $NAME ══"; echo "  올릴 버전 $V ($B) · App Store 현재 $CUR"

  T=$(newtab "https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight")
  if ! waitjs "$T" "location.pathname.includes('/version/')&&(!!document.getElementById('whatsNew')||location.pathname.endsWith('/deliverable'))" 45; then
    echo "  ⚠ 버전 화면이 안 열림(로그인/권한 화면?)"; rec "⚠" "$NAME" "App Store Connect 버전 화면이 안 열림 — 로그인 확인"; continue; fi
  # '/inflight' = 제출 준비 중 버전이 있음. '/deliverable' = 배포 준비됨(이미 나간 버전) 화면 → 새 버전을 만들어야 함
  if [ "$(tjs "$T" "location.pathname.endsWith('/inflight')&&!!document.getElementById('whatsNew')")" != true ]; then
    # [C] '제출 준비 중' 버전이 없으면 [iOS 앱 추가] 로 새 버전 만들기
    tjs "$T" "document.querySelector('[aria-label=\"iOS 앱 추가\"]')?.click();1" >/dev/null
    if ! waitjs "$T" "[...document.querySelectorAll('input#versionString')].some(x=>x.offsetParent&&x.value==='')" 10; then
      echo "  ⚠ 새 버전 만들기 창이 안 열림"; rec "⚠" "$NAME" "[iOS 앱 추가] 창이 안 열림 — 직접 버전 $V 만들기"; continue; fi
    tjs "$T" "(()=>{const i=[...document.querySelectorAll('input#versionString')].filter(x=>x.offsetParent&&x.value==='').pop(); i.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(i,'$V'); i.dispatchEvent(new Event('input',{bubbles:true})); i.dispatchEvent(new Event('change',{bubbles:true})); return 1})()" >/dev/null; sleep 1
    if [ "$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].filter(b=>b.offsetParent&&b.innerText.trim()==='생성').pop(); if(!b||b.disabled) return 'off'; b.click(); return 'ok'})()")" != ok ]; then
      echo "  ⚠ [생성] 버튼이 안 켜짐(버전 $V 이미 있거나 형식 문제)"; rec "⚠" "$NAME" "버전 $V 만들기 실패 — 이 탭에서 확인"; continue; fi
    if ! waitjs "$T" "location.pathname.endsWith('/inflight')&&!!document.getElementById('whatsNew')" 30; then
      echo "  ⚠ 버전 생성 후 화면이 안 열림"; rec "⚠" "$NAME" "버전 $V 생성 후 화면 확인 필요"; continue; fi
    echo "  ✅ 새 버전 $V 만듦"
  fi
  PV=$(tjs "$T" "(document.body.innerText.match(/iOS 앱\s*버전\s*([0-9.]+)/)||['',''])[1]")
  if [ "$PV" != "$V" ]; then echo "  ⚠ 열린 버전이 $PV (올릴 버전 $V)"; rec "⚠" "$NAME" "제출 준비 중 버전이 $PV 인데 올릴 버전은 $V — 이 탭에서 확인"; continue; fi
  echo "  ✅ 버전 $V 화면"

  # [D] 이 버전의 새로운 기능 — 비어 있을 때만 입력
  WN=$(tjs "$T" "(()=>{const t=document.getElementById('whatsNew'); if(t.value.trim()) return 'kept'; t.focus(); Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(t,'$NOTE'); t.dispatchEvent(new Event('input',{bubbles:true})); t.dispatchEvent(new Event('change',{bubbles:true})); t.blur(); return 'set'})()")
  [ "$WN" = set ] && echo "  ✅ 이 버전의 새로운 기능 입력: $NOTE" || echo "  ℹ 새로운 기능은 이미 있어서 그대로 둠"

  # [E] 빌드 선택
  HASBUILD=$(tjs "$T" "/빌드 (빌드 )?버전.{0,60}?\\s($VR $BR|$BR $VR)\\s/.test(document.body.innerText.replace(/\\s+/g,' '))")
  if [ "$HASBUILD" = true ]; then echo "  ℹ 빌드 $V ($B) 이미 선택돼 있음"
  else
    tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='빌드 추가'); if(!b) return 'nobtn'; b.click(); return 'ok'})()" >/dev/null
    if ! waitjs "$T" "[...document.querySelectorAll('input[type=radio]')].some(i=>/^[0-9a-f-]{36}\$/.test(i.id))" 15; then
      tjs "$T" "[...document.querySelectorAll('button')].filter(x=>x.innerText.trim()==='취소').pop()?.click();1" >/dev/null
      echo "  ⚠ 선택할 빌드가 없음(처리 중이거나 미업로드)"; NOBUILD+=("$S:$APPID:$V"); rec "⚠" "$NAME" "빌드 $V ($B) 없음 — TestFlight 처리 완료 후 다시 실행 (새로운 기능은 입력됨)"; tjs "$T" "$SAVEJS" >/dev/null; continue; fi
    PICK=$(tjs "$T" "(()=>{const rs=[...document.querySelectorAll('input[type=radio]')].filter(i=>/^[0-9a-f-]{36}\$/.test(i.id)); for(const r of rs){let e=r; for(let k=0;k<5&&e;k++){e=e.parentElement; if(e&&/^\s*($VR\s+$BR|$BR\s+$VR)(\s|\$)/.test(e.innerText||'')){r.click(); return 'picked'}}} return 'nomatch:'+rs.length})()")
    if [ "$PICK" != picked ]; then
      tjs "$T" "[...document.querySelectorAll('button')].filter(x=>x.innerText.trim()==='취소').pop()?.click();1" >/dev/null
      echo "  ⚠ 빌드 $V ($B) 를 목록에서 못 찾음($PICK)"; rec "⚠" "$NAME" "빌드 목록에 $V ($B) 없음($PICK) — 이 탭에서 직접 선택"; continue; fi
    sleep 1; tjs "$T" "[...document.querySelectorAll('button')].filter(x=>x.innerText.trim()==='완료').pop()?.click();1" >/dev/null; sleep 3
    BR2=$(tjs "$T" "/빌드 (빌드 )?버전.{0,60}?\\s($VR $BR|$BR $VR)\\s/.test(document.body.innerText.replace(/\\s+/g,' '))")
    if [[ "$BR2" != true* ]]; then
      echo "  ⚠ 빌드 선택 후 화면에 반영 안 됨"; rec "⚠" "$NAME" "빌드 선택이 반영되지 않음 — 이 탭에서 확인"; continue; fi
    echo "  ✅ 빌드 $V ($B) 선택"
  fi

  # 수출 규정(암호화): '위에 언급된 알고리즘에 모두 해당하지 않음'
  if [ "$(tjs "$T" "document.body.innerText.includes('수출 규정 관련 문서 누락')")" = true ]; then
    tjs "$T" "[...document.querySelectorAll('button,a')].find(x=>x.innerText.trim()==='관리')?.click();1" >/dev/null
    if waitjs "$T" "!!document.querySelector('input[name=encryptionCheck]')" 10; then
      tjs "$T" "document.querySelector('input[name=encryptionCheck][value=notProprietaryOrStandardEncryption]').click();1" >/dev/null; sleep 1
      tjs "$T" "[...document.querySelectorAll('a')].find(x=>(x.innerText||'').trim()==='저장')?.click();1" >/dev/null; sleep 4
    fi
    if [ "$(tjs "$T" "document.body.innerText.includes('수출 규정 관련 문서 누락')")" = true ]; then
      echo "  ⚠ 수출 규정 문서 누락이 안 풀림"; rec "⚠" "$NAME" "수출 규정(암호화) 답변 저장 실패 — 이 탭에서 [관리]로 직접"; continue; fi
    echo "  ✅ 수출 규정: 해당하지 않음 저장"
  fi

  # [E2] App Store 버전 출시 = '수동으로 버전 출시' 확인 (아니면 수동으로 바꿈; RELEASE_FIX=0 이면 확인만)
  RELWARN=""
  REL=$(tjs "$T" "${RELJS//__FIX__/$([ "${RELEASE_FIX:-1}" = 0 ] && echo false || echo true)}")
  case "$REL" in
    manual)   echo "  ✅ 출시 방식: 수동으로 버전 출시 (확인됨)" ;;
    fixed:*)  echo "  ✅ 출시 방식: '${REL#fixed:}' → 수동으로 버전 출시 로 바꿈 (아래 [저장]에 반영)" ;;
    other:*)  echo "  ⚠ 출시 방식이 수동이 아님: '${REL#other:}' (RELEASE_FIX=0 이라 바꾸지 않음)"; RELWARN="출시 방식이 '${REL#other:}' — 직접 '수동으로 버전 출시' 로 바꾸기" ;;
    failfix:*) echo "  ⚠ 출시 방식을 수동으로 바꾸지 못함 (원래 '${REL#failfix:}')"; RELWARN="출시 방식을 수동으로 못 바꿈(원래 '${REL#failfix:}') — 이 탭에서 직접" ;;
    *)        echo "  ⚠ 출시 방식(App Store 버전 출시) 라디오를 못 찾음"; RELWARN="출시 방식(수동으로 버전 출시) 확인 못 함 — 이 탭에서 직접 확인" ;;
  esac

  # [F] 저장
  SV=$(tjs "$T" "$SAVEJS"); sleep 3
  if [ "$SV" = ok ]; then
    if waitjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='저장'); return !b||b.disabled})()" 20; then echo "  ✅ 저장"; else echo "  ⚠ 저장 후에도 [저장]이 켜져 있음"; rec "⚠" "$NAME" "[저장] 완료가 확인 안 됨 — 이 탭에서 확인"; continue; fi
  fi
  waitjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가'); return !!b&&!b.disabled})()" 15 || true   # 저장 직후엔 잠시 꺼져 있음
  ADD=$(tjs "$T" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>x.innerText.trim()==='심사에 추가'); return b?(b.disabled?'off':'on'):'none'})()")
  echo "  ✅ 완료 · [심사에 추가] $ADD (안 누름)"
  if [ -n "$RELWARN" ]; then rec "⚠" "$NAME" "버전 $V ($B) 저장됨 — 단, $RELWARN"
  else rec "✅" "$NAME" "버전 $V ($B) · 새로운 기능·빌드·수출규정·출시 방식(수동) 저장됨 — 직접 [심사에 추가] → [심사에 제출]"; fi
done

OK=0; WARN=0; FAIL=0; DONE=(); RERUN=()
REPORT="$CONSOLE_REPORT_DIR/애플준비_결과_$STAMP.md"
{ echo "# 애플 배포 준비 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
  echo "| 결과 | 샵 | shop_id | 사유 / 다음 할 일 |"; echo "|---|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do
  IFS='|' read -r ic nm id why <<<"$r"
  case "$ic" in ✅) OK=$((OK+1)); DONE+=("$id");; ⚠|ℹ) WARN=$((WARN+1)); RERUN+=("$id");; *) FAIL=$((FAIL+1));; esac
  printf ' %s %s (%s) — %s\n' "$ic" "$nm" "$id" "$why"
  echo "| $ic | $nm | \`$id\` | $why |" >> "$REPORT"
done
echo; echo " ✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL   (총 ${#ROWS[@]})"
{ echo; echo "**✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL** (총 ${#ROWS[@]})"; } >> "$REPORT"
echo " 📄 결과 파일: $REPORT"
# --- 다음 행동 (샵 id 를 채운 명령으로 안내) ---
NEXT() {
  echo "──────── 다음에 할 일 ────────"
  if [ ${#NOBUILD[@]} -gt 0 ]; then
    echo " [1] 빌드가 없는 샵 → 빌드 업로드 (샵마다, y 물으면 y)"
    for x in "${NOBUILD[@]}"; do IFS=: read -r sid aid ver <<<"$x"; echo "       UPLOAD=1 bash $SCRIPTS_DIR/archive.sh $sid"; done
    echo " [2] 처리 완료 확인 (10~30분) — 해당 버전 빌드가 '처리 중'이 아니면 OK"
    for x in "${NOBUILD[@]}"; do IFS=: read -r sid aid ver <<<"$x"; echo "       https://appstoreconnect.apple.com/apps/$aid/testflight/ios   ($sid, 빌드 $ver)"; done
  fi
  if [ ${#RERUN[@]} -gt 0 ]; then
    [ ${#NOBUILD[@]} -gt 0 ] && N=3 || N=1
    echo " [$N] ⚠ 샵 다시 준비 (원인 해결·빌드 처리 완료 후 — 이미 된 단계는 건너뜀)"
    echo "       bash mobile-deploy-scripts/ios_prep.sh ${RERUN[*]}"
  fi
  if [ ${#DONE[@]} -gt 0 ]; then
    echo " [제출] ✅ 샵(${DONE[*]}) 탭에서: 오른쪽 위 [심사에 추가] → 안내대로 → ★ [심사에 제출] (직접)"
  fi
  echo " ⛔ 스크립트는 심사 추가·제출을 누르지 않았음"
  echo "────────────────────────────────────────"
}
NEXT
{ echo; echo "## 다음에 할 일"; echo '```'; NEXT; echo '```'; } >> "$REPORT"
