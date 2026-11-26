#!/bin/bash
# 구글 플레이 배포 준비(크롬 자동) — shop_id 를 여러 개 나열하면 순서대로 '저장 + 게시 개요 이동'까지 하고 다음 샵으로 넘어감
#   bash play_prep.sh demoshop06 demoshop15
#   신규 앱(첫 출시):  NEWAPP=1 NOTE="앱 신규 출시" bash play_prep.sh demoshop01 demoshop14   (출시명=versionName, 버전은 build.gradle 기준)
# 샵마다: 프로덕션 트랙 → [새 버전 만들기] → aab 업로드(로컬에서 페이지로 주입) → 출시명·출시 노트 입력
#         → [다음] → 오류 확인(오류 있으면 멈추고 ⚠) → 출시율 100% 확인(신규 앱은 칸 없음) → [저장] → [개요로 이동] → 관리형 게시 '사용 설정됨'
# 샵마다 새 탭(전용 새 창)에 게시 개요 화면으로 남겨 둠
# ⛔ [검토를 위해 변경사항 제출] / [변경사항 게시] 는 어디에서도 누르지 않음 → 직접
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + Play 콘솔에 로그인된 크롬 (비밀번호는 입력하지 않음)
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
NOTE=${NOTE:-$CONSOLE_RELEASE_NOTE}
# 다른 프로그램이 이미 쓰는 포트면 aab 가 안 넘어가서(Failed to fetch) 비어 있는 포트를 골라 쓴다 (PORT=숫자 로 직접 지정도 가능)
PORT=${PORT:-$(python3 -I -c "import socket;s=socket.socket();s.bind(('127.0.0.1',0));print(s.getsockname()[1])")}
[ $# -eq 0 ] && { echo "사용법: bash $0 <shop_id> [더 많은 shop_id ...]"; exit 1; }
[ -d "$OUT" ] || { echo "❌ 빌드 폴더 없음: $OUT (NAS 마운트 확인)"; exit 1; }

# --- aab 를 페이지로 넘겨 줄 로컬 서버 (127.0.0.1 전용, 끝나면 종료) ---
python3 -I - "$PORT" "$OUT" >/dev/null 2>&1 <<'PYEOF' &
import sys,os,http.server
class H(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Access-Control-Allow-Origin","*"); self.send_header("Access-Control-Allow-Private-Network","true"); super().end_headers()
    def log_message(self,*a): pass
os.chdir(sys.argv[2]); http.server.ThreadingHTTPServer(("127.0.0.1",int(sys.argv[1])),H).serve_forever()
PYEOF
SRV=$!; trap 'kill $SRV 2>/dev/null' EXIT; sleep 1
kill -0 $SRV 2>/dev/null || { echo "❌ aab 전달용 로컬 서버가 안 떴음 (포트 $PORT)"; exit 1; }

# --- 크롬 제어 (전용 창 W 안에 샵마다 탭 T) ---
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/chrome_window.sh"   # 크롬 프로필 고정(CHROME_PROFILE 로 지정, 없으면 첫 프로필)
W=$(chrome_reuse_window)   # 이미 열려 있는(로그인된) 평소 크롬 창을 그대로 사용 — 새 창 안 엶, 크기 안 바꿈
[ -z "$W" ] && { echo "❌ 크롬 창을 못 찾음 (크롬이 켜져 있는지·자동화 권한 확인)"; exit 1; }
# 크롬 조작은 chrome_pid.js(JXA, 프로세스 id 지정) — 블로그 자동화 등 다른 크롬이 떠 있어도 평소 크롬만 조작
_SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export CHROME_PID="${CHROME_PID:-$(chrome_main_pid)}"
CH() { osascript -l JavaScript "$_SELF/chrome_pid.js" "$@" 2>/dev/null; }
newtab() { CH newtab "$W" "$1"; }          # $1=url → tab id
tjs() { CH tjs "$W" "$1" "$2"; }           # $1=tab id  $2=js
waitjs() {  # $1=tab $2=조건 JS(true 가 될 때까지) $3=최대 반복(1초)
  for _ in $(seq "${3:-30}"); do [ "$(tjs "$1" "$2")" = true ] && return 0; sleep 1; done; return 1; }
clickbtn() {  # $1=tab $2=버튼 글자(정확히 일치) → ok / nobtn
  tjs "$1" "(()=>{const b=[...document.querySelectorAll('button')].find(x=>(x.innerText||'').trim()==='$2'&&!x.disabled); if(!b) return 'nobtn'; b.click(); return 'ok'})()"; }
BTNON() { echo "[...document.querySelectorAll('button')].some(x=>(x.innerText||'').trim()==='$1'&&!x.disabled&&x.getAttribute('aria-disabled')!=='true')"; }

# 쉘 따옴표/중괄호 문제를 피하려고 JS 는 작은따옴표 변수로
SAVECLICK='(()=>{const b=[...document.querySelectorAll("button")].filter(x=>x.offsetParent&&x.innerText.trim()==="저장")[0]; if(!b) return "none"; b.focus(); b.click(); return "clicked"})()'
SUBMITON='[...document.querySelectorAll("button")].some(x=>/^검토를 위해 변경사항 [0-9]+개 제출$/.test((x.innerText||"").trim())&&!x.disabled)'
MGTRIG='(()=>{const t=[...document.querySelectorAll("div[role=button]")].filter(b=>b.offsetParent&&/관리형 게시가 사용/.test(b.innerText))[0]; if(!t) return "none"; t.focus(); for(const ev of ["mousedown","mouseup","click"]) t.dispatchEvent(new MouseEvent(ev,{bubbles:true})); return "ok"})()'
MGPICK='(()=>{const o=[...document.querySelectorAll("div")].find(o=>o.offsetParent&&o.children.length===0&&(o.innerText||"").trim()==="관리형 게시가 사용 설정됨"); if(!o) return "none"; o.click(); return "picked"})()'
OPENDRAFT='(()=>{const b=[...document.querySelectorAll("a,button")].filter(x=>x.offsetParent&&x.innerText.trim()==="버전 수정")[0]; if(!b) return "none"; b.click(); return "ok"})()'
ROWS=(); STAMP=$(date +%Y%m%d_%H%M)
rec() { ROWS+=("$1|$2|$S|$3"); }   # 아이콘|샵|shop_id|사유
for S in "$@"; do
  IFS='|' read -r NAME LINK CUR < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print("|".join([r["app_name(최종)"],r["Play 링크"],r["안드 현재(Play)"]])); break
PYEOF
)
  if [ -z "$LINK" ]; then echo "❌ $S: CSV 에서 못 찾음 (Play 링크 없음) → 건너뜀"; NAME="$S"; rec "❌" "$NAME" "CSV 에 없음/Play 링크 없음"; continue; fi
  D="$OUT/new_$S/$S"; AABREL="new_$S/$S/build/app/outputs/bundle/release/app-release.aab"; AAB="$OUT/$AABREL"
  echo "══ $S · $NAME ══"
  if [ ! -f "$AAB" ]; then echo "  ❌ aab 없음 → 건너뜀"; rec "❌" "$NAME" "aab 없음: $AABREL"; continue; fi
  VER=$(grep -m1 '^version:' "$D/pubspec.yaml" | sed 's/version: *//'); NAMEV=${VER%%+*}; NAMEV=${NAMEV%.0}; CODE=${VER##*+}; REL="$CODE ($NAMEV)"
  if [ "${NEWAPP:-0}" = 1 ]; then   # 신규 앱: 버전은 android/app/build.gradle 값(pubspec 아님) · 출시명은 versionName 그대로(예: 10.0) · 출시 노트는 NOTE (예: 앱 신규 출시)
    GC=$(sed -n 's/.*versionCode *= *\([0-9]*\).*/\1/p' "$D/android/app/build.gradle" | head -1); GN=$(sed -n 's/.*versionName *= *"\([^"]*\)".*/\1/p' "$D/android/app/build.gradle" | head -1)
    [ -n "$GC" ] && [ -n "$GN" ] && { VER="$GN+$GC"; CODE=$GC; REL="$GN"; }
  fi
  # 소스에 versionCode 가 직접 적힌 샵(외부 업체 소스 등)은 pubspec 이 아니라 build.gradle 값으로 빌드됨 → 둘이 다르면 pubspec 대로 올라가지 않으니 멈춤
  GCODE=$(sed -n 's/^[^\/]*versionCode *= *\([0-9][0-9]*\).*/\1/p' "$D/android/app/build.gradle" 2>/dev/null | head -1)
  if [ "${NEWAPP:-0}" != 1 ] && [ -n "$GCODE" ] && [ "$GCODE" != "$CODE" ]; then
    echo "  ❌ build.gradle 의 versionCode($GCODE) ≠ pubspec($CODE) → 빌드는 build.gradle 값으로 됨. 맞춘 뒤 다시 빌드·실행"; rec "❌" "$NAME" "build.gradle versionCode $GCODE ≠ pubspec $CODE — 둘을 맞추고 재빌드"; continue; fi
  if [ "${CUR##*+}" -ge "$CODE" ] 2>/dev/null; then echo "  ❌ 빌드번호 $CODE ≤ Play 현재 ${CUR##*+} → 업로드 거부됨, 건너뜀"; rec "❌" "$NAME" "빌드번호 $CODE ≤ Play 현재 ${CUR##*+} (버전 확인)"; continue; fi
  echo "  빌드 $VER (Play 현재 $CUR) → 출시명 $REL"

  T=$(newtab "${LINK/releases\/overview/tracks/production}")
  OPENED=0
  if [ "${NEWAPP:-0}" = 1 ] && waitjs "$T" "/새 버전 만들기/.test(document.body.innerText)" 40; then   # 신규 앱: 이미 '제목 없는 버전(임시)' 이 있으면 [새 버전 만들기] 가 꺼져 있음 → 그 임시 버전을 [버전 수정] 으로 연다
    sleep 4
    if [ "$(tjs "$T" "$(BTNON '새 버전 만들기')")" != true ]; then
      # 화면이 덜 떠 있으면 탭/버튼이 아직 없음 → 최대 ~45초 동안 [출시] 탭 클릭 → [버전 수정] 을 반복 시도
      for _ in $(seq 15); do
        tjs "$T" "[...document.querySelectorAll('button,[role=tab]')].filter(b=>b.offsetParent&&b.innerText.trim()==='출시').pop()?.click();1" >/dev/null; sleep 2
        if [ "$(tjs "$T" "$OPENDRAFT")" = ok ]; then OPENED=1; break; fi
        sleep 1
      done
    fi
  fi
  if [ "$OPENED" = 0 ] && ! waitjs "$T" "$(BTNON '새 버전 만들기')" 40; then
    WHERE=$(tjs "$T" "location.hostname"); WHY="'새 버전 만들기' 버튼 없음 (이미 초안이 있거나, 로그인/권한 화면: $WHERE)"
    echo "  ⚠ $WHY → 이 탭은 그대로 두고 다음 샵"; rec "⚠" "$NAME" "$WHY"; continue; fi
  [ "$OPENED" = 1 ] || clickbtn "$T" "새 버전 만들기" >/dev/null
  if ! waitjs "$T" "!!document.querySelector('input[type=file][multiple]')" 40; then echo "  ⚠ 업로드 화면 안 열림"; rec "⚠" "$NAME" "새 버전 화면(업로드 칸)이 안 열림"; continue; fi
  echo "  ✅ 새 버전 만들기"

  tjs "$T" "(()=>{window.__aab='start'; fetch('http://127.0.0.1:$PORT/$AABREL').then(r=>{if(!r.ok)throw new Error('http '+r.status);return r.blob()}).then(b=>{const dt=new DataTransfer();dt.items.add(new File([b],'app-release.aab'));const i=document.querySelector('input[type=file][multiple]');i.files=dt.files;i.dispatchEvent(new Event('change',{bubbles:true}));window.__aab='ok'}).catch(e=>window.__aab='ERR '+e)})();'go'" >/dev/null
  if ! waitjs "$T" "window.__aab==='ok'||String(window.__aab).startsWith('ERR')" 120 || [ "$(tjs "$T" "window.__aab")" != ok ]; then
    WHY="aab 주입 실패: $(tjs "$T" "window.__aab")"; echo "  ⚠ $WHY"; rec "⚠" "$NAME" "$WHY → 직접 업로드"; continue; fi
  echo "  ⏳ aab 업로드·최적화 대기 (최대 약 5분)"
  # 출시명은 업로드 중에도 입력 가능, 완료는 [다음] 활성화로 판단
  tjs "$T" "(()=>{const set=(el,v)=>{el.focus();const p=el.tagName==='TEXTAREA'?HTMLTextAreaElement.prototype:HTMLInputElement.prototype;Object.getOwnPropertyDescriptor(p,'value').set.call(el,v);el.dispatchEvent(new Event('input',{bubbles:true}));el.dispatchEvent(new Event('change',{bubbles:true}));el.blur()};
    set(document.querySelector('input[aria-label=\"출시명\"]'),'$REL'); set(document.querySelector('textarea[aria-label=\"출시 노트\"]'),'<ko-KR>\n$NOTE\n</ko-KR>'); return 'ok'})()" >/dev/null
  if ! waitjs "$T" "$(BTNON '다음')" 300; then
    WHY=$(tjs "$T" "(document.body.innerText.match(/(오류|실패|문제).{0,60}/)||['업로드 완료 안 됨'])[0]"); echo "  ⚠ [다음] 활성화 안 됨: $WHY"; rec "⚠" "$NAME" "업로드 후 [다음] 비활성: $WHY → 이 탭에서 확인"; continue; fi
  CHK=$(tjs "$T" "JSON.stringify([document.querySelector('input[aria-label=\"출시명\"]').value, document.querySelector('textarea[aria-label=\"출시 노트\"]').value.length])")
  echo "  ✅ aab 업로드 완료 · 출시명/노트 입력 $CHK"

  clickbtn "$T" "다음" >/dev/null
  if ! waitjs "$T" "location.pathname.endsWith('/review')||/출시율/.test(document.body.innerText)" 40; then echo "  ⚠ 미리보기 화면 안 열림"; rec "⚠" "$NAME" "[다음] 후 미리보기 화면이 안 열림"; continue; fi
  sleep 2
  # 출시율은 항상 100 — 비어 있거나 100 이 아니면 직접 입력
  RATEJS="(()=>{const i=[...document.querySelectorAll('input[type=text]')].find(x=>!x.getAttribute('aria-label')); return i?i.value:'noinput'})()"
  RATE=$(tjs "$T" "$RATEJS")
  if [ "$RATE" = noinput ]; then echo "  ℹ 출시율 칸 없음(신규 앱은 100% 고정) → 건너뜀"; RATE=100
  elif [ "$RATE" != "100.0" ] && [ "$RATE" != "100" ]; then
    tjs "$T" "(()=>{const i=[...document.querySelectorAll('input[type=text]')].find(x=>!x.getAttribute('aria-label')); if(!i) return 'noinput'; i.focus(); Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(i,'100'); i.dispatchEvent(new Event('input',{bubbles:true})); i.dispatchEvent(new Event('change',{bubbles:true})); i.blur(); return 'set'})()" >/dev/null; sleep 1.5
    RATE2=$(tjs "$T" "$RATEJS")
    if [ "$RATE2" = "100.0" ] || [ "$RATE2" = "100" ]; then echo "  ✅ 출시율 '$RATE' → 100 입력함"; RATE=100
    else echo "  ⚠ 출시율 입력 실패('$RATE' → '$RATE2')"; rec "⚠" "$NAME" "출시율을 100으로 못 넣음('$RATE2') — 이 탭에서 확인 후 직접 [저장]"; continue; fi
  fi
  # 번들이 이 출시에 실제로 붙었는지 확인: 미리보기의 '신규 설치 크기' 가 '-' 가 아닌 값으로 계산돼야 함 (번들이 없으면 '-' + 오류 "App Bundle을 업로드해야 합니다").
  #   같은 버전 코드가 이미 Play 에 있으면 새 파일이 무시돼 번들 없는 초안이 만들어짐. 화면이 늦게 뜨므로 최대 ~25초 기다림
  SIZEOK="(()=>{const m=document.body.innerText.match(/신규 설치 크기\\s*\\n?\\s*([^\\n]+)/); return !!m&&m[1].trim()!=='-'&&!/업로드해야 합니다/.test(document.body.innerText)})()"
  if ! waitjs "$T" "$SIZEOK" 25; then
    NOTIN=$(tjs "$T" "(()=>{const t=document.body.innerText; const i=t.indexOf('포함되지 않음'); return i>=0&&t.slice(i,i+600).includes('$REL')?'dup':'none'})()")
    if [ "$NOTIN" = dup ]; then WHY="번들이 출시에 안 붙음 — 버전 코드 $CODE 가 이미 Play 에 올라가 있어 새 파일이 무시됨(이전 빌드가 남아 있음). 버전 코드를 올려 다시 빌드"
    else WHY="번들이 출시에 안 붙음 (신규 설치 크기 '-' 또는 업로드 필요 오류) — 이 탭에서 확인"; fi
    echo "  ⚠ $WHY"; rec "⚠" "$NAME" "$WHY"; continue; fi
  echo "  ✅ 출시에 번들 $REL 포함 확인"
  ERRN=$(tjs "$T" "(document.body.innerText.match(/오류\\s*(\\d+)개/)||[0,0])[1]")   # 출시율을 맞춘 뒤 오류 확인 (출시율 비어 있으면 그것 때문에 오류가 뜰 수 있음)
  if [ "${ERRN:-0}" != 0 ]; then echo "  ⚠ 오류 ${ERRN}개 → 저장 안 하고 이 탭에 남김"; rec "⚠" "$NAME" "미리보기에 오류 ${ERRN}개 — 이 탭에서 확인 후 직접 [저장]"; continue; fi
  WARNN=$(tjs "$T" "(document.body.innerText.match(/경고\s*(\d+)개/)||[0,0])[1]")
  SAVED=0
  for _ in 1 2 3; do   # [저장] 첫 클릭이 안 먹는 일이 있어 확인창이 뜰 때까지 재클릭
    tjs "$T" "$SAVECLICK" >/dev/null
    if waitjs "$T" "$(BTNON '개요로 이동')" 10; then SAVED=1; break; fi
  done
  if [ "$SAVED" != 1 ]; then echo "  ⚠ 저장 후 '개요로 이동' 안 뜸"; rec "⚠" "$NAME" "[저장] 후 확인창이 안 뜸 — 이 탭에서 확인"; continue; fi
  echo "  ✅ 저장 (오류 0 · 경고 ${WARNN:-0} · 출시율 100)"
  clickbtn "$T" "개요로 이동" >/dev/null
  waitjs "$T" "location.pathname.endsWith('/publishing')&&$SUBMITON" 60 || true
  MG=$(tjs "$T" "(document.body.innerText.match(/관리형 게시가 (사용 중지됨|사용 설정됨)/)||[''])[0]")
  MGNOTE=""
  if [[ "$MG" == *중지* ]]; then   # 관리형 게시는 항상 '사용 설정됨'이어야 함 → 꺼져 있으면 켬 (제출은 안 함)
    for _ in 1 2 3 4; do   # 열기(마우스 이벤트) → 목록에서 '사용 설정됨' 선택, 안 열리면 재시도
      tjs "$T" "$MGTRIG" >/dev/null; sleep 2.5
      [ "$(tjs "$T" "$MGPICK")" = picked ] && break
    done; sleep 2.5
    MG=$(tjs "$T" "(document.body.innerText.match(/관리형 게시가 (사용 중지됨|사용 설정됨)/)||[''])[0]")
    if [[ "$MG" == *설정* ]]; then echo "  ✅ 관리형 게시 '사용 중지' → '사용 설정됨'으로 변경함"; MGNOTE=" · 관리형 게시 중지→설정으로 변경함"
    else echo "  ⚠ 관리형 게시를 켜지 못함($MG)"; fi
  fi
  SUBM=$(tjs "$T" "$SUBMITON")
  if [ "$SUBM" = true ]; then echo "  ✅ 게시 개요 도착 · ${MG:-관리형 게시 문구 못 찾음} · 제출 버튼은 안 누름"; else echo "  ⚠ 게시 개요에서 제출 버튼 못 찾음"; fi
  EXTRA="$MGNOTE"; case "$MG" in *중지*) EXTRA=" · ⚠ 관리형 게시 '사용 중지'인 채로 남음 → 직접 '사용 설정됨'으로 바꾼 뒤 제출 (안 바꾸면 심사 통과 즉시 자동 게시됨)";; esac
  case "$MG" in *중지*) SUBM=warn;; esac
  if [ "$SUBM" = true ]; then rec "✅" "$NAME" "출시명 $REL · 저장됨(경고 ${WARNN:-0}) · 게시 개요 대기 — 빠른검사 후 [제출] 직접$EXTRA"
  elif [ "$SUBM" = warn ]; then rec "⚠" "$NAME" "저장됨 · 관리형 게시를 못 켬 — 이 탭에서 확인$EXTRA"
  else rec "⚠" "$NAME" "저장은 됐으나 게시 개요에서 제출 버튼을 못 찾음 — 이 탭에서 확인$EXTRA"; fi
done

OK=0; WARN=0; FAIL=0
REPORT="$CONSOLE_REPORT_DIR/플레이준비_결과_$STAMP.md"
{ echo "# 플레이 배포 준비 결과 ($(date '+%Y-%m-%d %H:%M'))"; echo
  echo "| 결과 | 샵 | shop_id | 사유 / 다음 할 일 |"; echo "|---|---|---|---|"; } > "$REPORT"
echo; echo "──────── 결과 ────────"
for r in "${ROWS[@]}"; do
  IFS='|' read -r ic nm id why <<<"$r"
  case "$ic" in ✅) OK=$((OK+1));; ⚠|ℹ) WARN=$((WARN+1));; *) FAIL=$((FAIL+1));; esac
  printf ' %s %s (%s) — %s\n' "$ic" "$nm" "$id" "$why"
  echo "| $ic | $nm | \`$id\` | $why |" >> "$REPORT"
done
echo; echo " ✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL   (총 ${#ROWS[@]})"
{ echo; echo "**✅ 성공 $OK · ⚠ 직접 확인 $WARN · ❌ 실패 $FAIL** (총 ${#ROWS[@]})"; } >> "$REPORT"
echo " 📄 결과 파일: $REPORT"
cat <<'EOT'
──────── 이제 샵마다 (탭) ────────
 [1] 게시 개요에서 '빠른 검사' 끝날 때까지 대기 (최대 14분)
 [2] ★ 아래쪽 '변경사항이 아직 검토를 위해 제출되지 않음' 의 [검토를 위해 변경사항 1개 제출] 직접 클릭
 [3] 심사 통과 후 '게시 준비됨' 칸의 [변경사항 N개 게시] 직접 클릭 (관리형 게시 '사용 설정됨'일 때)
 ⛔ 스크립트는 제출·게시를 누르지 않았음
────────────────────────────────────────
EOT
