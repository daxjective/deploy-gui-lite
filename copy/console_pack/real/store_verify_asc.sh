#!/bin/bash
# 올리려던 iOS 버전이 App Store Connect '앱 심사' 제출 이력에서 '심사 완료됨'인지 읽는다 (읽기만, 버튼 안 누름)
#   bash store_verify_asc.sh <shop_id> [shop_id ...]
#   bash store_verify_asc.sh -f 목록파일      (한 줄에 shop_id 하나)
# 올리려던 버전 = $OUT/new_<샵>/<샵>/ios/Runner/Info.plist 의 CFBundleShortVersionString
# 결과: 터미널 표 + console_reports/ASC제출이력_날짜_시각.csv
#   ✅ 심사 통과·출시 대기  올리려던 버전의 제출이 '심사 완료됨' 이고 아직 공개 버전은 낮음
#   ✅ 출시됨              올리려던 버전이 심사 완료이고 스토어 공개 버전과 같음
#   ⚠ 심사 중/대기/거부 등  제출은 있으나 완료가 아님(상태 원문을 적음)
#   ⚠ 제출 기록 없음        올리려던 버전의 제출 이력이 없음(초안·미제출). 다른 버전 기록은 메모에 남김
#   ❌ 확인 못 함           화면이 안 열림, 앱 ID 없음, plist 없음
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
if [ "$1" = "-f" ]; then SHOPS=($(grep -v '^#' "$2")); else SHOPS=("$@"); fi
[ ${#SHOPS[@]} -eq 0 ] && { sed -n 2,13p "$0"; exit 1; }

source "$H/chrome_window.sh"
W=$(chrome_new_window)
[ -z "$W" ] && { echo "❌ 크롬 창 생성 실패"; exit 1; }
CH setbounds "$W" 0 25 900 950 >/dev/null
T=$(CH activetab "$W")
tjs() { CH tjs "$W" "$T" "$1"; }
goto() { tjs "location.href='$1';1" >/dev/null; }
waitjs() { for _ in $(seq "${2:-30}"); do [ "$(tjs "$1")" = true ] && return 0; sleep 1; done; return 1; }
trap 'chrome_close_window "$W" >/dev/null 2>&1' EXIT   # 이 스크립트가 연 창만 id 로 닫는다

# 화면 → '사이드바상태@@버전:상태;버전:상태' (제출 이력이 없으면 뒤쪽이 비어 있음)
READJS=$(cat <<'JS'
(()=>{const L=document.body.innerText.split('\n').map(s=>s.trim()).filter(Boolean);
 const side=(L.find(s=>/^[0-9.]+\s+\S/.test(s)&&!/^iOS/.test(s))||'').replace(/\s+/g,' ');
 const out=[]; L.forEach((s,k)=>{const m=s.match(/^iOS ([0-9.]+)$/); if(m&&L[k+3]) out.push(m[1]+':'+L[k+3]);});
 return side+'@@'+out.join(';')})()
JS
)
STAMP=$(date +%Y%m%d_%H%M); REPORT="$CONSOLE_REPORT_DIR/ASC제출이력_$STAMP"
: > "$REPORT.rows"; n=0; TOTAL=${#SHOPS[@]}
for S in "${SHOPS[@]}"; do
  n=$((n+1)); [ $n -gt 1 ] && sleep "${GAP:-4}"   # 연달아 열면 Apple 이 오류 화면을 띄움
  IFS='|' read -r NAME APPID < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys,re
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print(r["app_name(최종)"]+"|"+re.sub(r"\D","",r["ios_store_id"])); break
PYEOF
)
  PL="$OUT/new_$S/$S/ios/Runner/Info.plist"; TV=""
  [ -f "$PL" ] && TV=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL" 2>/dev/null)
  if [ -z "$APPID" ] || [ -z "$TV" ]; then
    printf '(%s/%s) ❌ %-16s 앱 ID 또는 올리려던 버전 없음\n' "$n" "$TOTAL" "$S"; echo "$S|$NAME|$TV||❌ 확인 못 함|앱 ID 또는 plist 없음" >> "$REPORT.rows"; continue; fi
  URL="https://appstoreconnect.apple.com/apps/$APPID/distribution/reviewsubmissions"
  OPENED=0
  for TRY in 1 2; do
    goto "$URL"
    # 제출 이력이 비어 있으면 '제출한 항목이 여기에 표시됩니다' 문구가 뜨므로 제출된/제출한 둘 다 인정
    waitjs "location.pathname.includes('/apps/$APPID/')&&/앱 심사에 제출(된|한)/.test(document.body.innerText)" 35 && { OPENED=1; break; }
    sleep 3
  done
  if [ $OPENED = 0 ]; then
    printf '(%s/%s) ❌ %-16s 화면이 안 열림(로그인/오류?)\n' "$n" "$TOTAL" "$S"; echo "$S|$NAME|$TV||❌ 확인 못 함|화면이 안 열림" >> "$REPORT.rows"; continue; fi
  sleep 2
  RAW=$(tjs "$READJS")
  echo "$S|$NAME|$TV|$RAW" >> "$REPORT.rows"
  printf '(%s/%s) 읽음 %-16s 올릴 %-6s %s\n' "$n" "$TOTAL" "$S" "$TV" "$RAW"
done

python3 - "$REPORT" <<'PYEOF'
import sys,csv,collections
base=sys.argv[1]; out=[]
for l in open(base+".rows",encoding="utf-8"):
    p=l.rstrip("\n").split("|")
    if len(p)==6: out.append(p); continue          # 이미 ❌ 로 끝난 줄
    s,nm,tv,raw=p[0],p[1],p[2],"|".join(p[3:])
    side,_,subs=raw.partition("@@")
    items=[x.split(":",1) for x in subs.split(";") if ":" in x]
    mine=[st for v,st in items if v==tv]
    others=[f"{v} {st}" for v,st in items if v!=tv][:3]
    if mine and "심사 완료됨" in mine[0]:
        verdict="✅ 심사 통과"; memo="사이드바: "+side
    elif mine:
        verdict="⚠ "+mine[0]; memo="사이드바: "+side
    else:
        verdict="⚠ 제출 기록 없음"; memo="사이드바: "+side
    if others: memo+=" · 다른 버전 기록: "+", ".join(others)
    out.append([s,nm,tv,side,verdict,memo])
with open(base+".csv","w",newline="",encoding="utf-8-sig") as f:
    w=csv.writer(f); w.writerow(["shop_id","앱 이름","올리려던 버전","사이드바 상태","판정","메모"]); w.writerows(out)
print("\n요약",dict(collections.Counter(r[4] for r in out)),"→",base+".csv")
PYEOF
