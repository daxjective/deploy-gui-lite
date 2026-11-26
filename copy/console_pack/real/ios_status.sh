#!/bin/bash
# iOS 진행 상태 조사(읽기만) — 샵마다 App Store Connect 버전 화면의 상태를 읽어 '어디까지 갔는지' 표·CSV 로 정리
#   bash ios_status.sh                 (iOS 업로드한 샵만 = ios_uploaded.txt, 시트 순서대로)
#   ALL=1 bash ios_status.sh           (시트 전체 샵 · 이미지 안 온 샵은 조회 없이 'asset 대기(CS)')
#   bash ios_status.sh demoshop03 demoshop04   (골라서)
# 단계: ⓪ 새 버전 없음 → ① 빌드만 업로드(버전 미생성) → ② 준비 중(제출 전) → ③ 제출 초안(직접 제출 남음)
#       → ④ 심사 대기 → ⑤ 심사 중 → ⑥ 심사 통과(출시 대기) → ⑦ 출시 완료   (⚠ 거부됨 / ? 모름)
# 결과: 터미널 표 + console_reports/iOS상태_날짜_시각.csv (시트 순서) + 같은 이름_시트붙여넣기.tsv (상태 | URL 두 칸, 시트에 그대로 붙여넣기)
# 아무것도 바꾸지 않음: 버전 화면을 열어 글자만 읽음. (⓪ 인 샵만 TestFlight 에 빌드가 있는지 tf_check.sh 로 추가 확인, TF=0 이면 생략)
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + App Store Connect 에 로그인된 크롬
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
ORDER="$CONSOLE_ORDER_FILE"
OUT=${OUT:-$OUT_DIR}
UPL="$CONSOLE_UPLOADED_FILE"
if [ $# -gt 0 ]; then SHOPS=("$@")
elif [ "$ALL" = 1 ]; then SHOPS=($(grep -v '^#' "$ORDER"))                      # ALL=1 : 시트 전체 샵
else SHOPS=(); for s in $(grep -v '^#' "$ORDER"); do grep -qx "$s" <(grep -v '^#' "$UPL") && SHOPS+=("$s"); done; fi   # 기본 : iOS 업로드한 샵만(시트 순서)

# 이미지(아이콘·스플래시) 아직 안 온 샵 = ig_ 원본도 없고 assets/<샵>/ 에 icon·splash 도 없음 → ALL=1 일 때 Apple 조회 없이 'asset 대기(CS)'
ASSETS=${ASSETS:-$ASSETS_DIR}
WAITA=$(python3 -I - "$CSV" "$ASSETS" <<'PYEOF'
import csv,sys,os
seen=set()
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    s=r["shop_id"]
    if s in seen: continue
    seen.add(s); d=os.path.join(sys.argv[2],s)
    ok=os.path.isdir(d) and any(f.startswith("icon") for f in os.listdir(d)) and any(f.startswith("splash") for f in os.listdir(d))
    if r["ig_존재여부"]!="O" and not ok: print(s)
PYEOF
)
WAITA=" $(echo $WAITA) "

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/chrome_window.sh"   # 크롬 프로필 고정(CHROME_PROFILE 로 지정, 없으면 첫 프로필)
W=$(chrome_new_window)
[ -z "$W" ] && { echo "❌ 크롬 창 생성 실패 (크롬 설치/자동화 권한 확인)"; exit 1; }
CH setbounds "$W" 0 25 900 950 >/dev/null
T=$(CH activetab "$W")
tjs() { CH tjs "$W" "$T" "$1"; }
goto() { tjs "location.href='$1';1" >/dev/null; }
waitjs() { for _ in $(seq "${2:-30}"); do [ "$(tjs "$1")" = true ] && return 0; sleep 1; done; return 1; }

# 화면에서 '버전|상태|제출초안여부|빌드누락여부' 읽기
READJS=$(cat <<'JS'
(()=>{const t=document.body.innerText; const m=t.match(/iOS 앱\s*버전\s*([0-9.]+)\s*\n?\s*([^\n]+)/);
 if(!m) return ''; const st=m[2].replace(/\s+/g,' ').trim();
 return m[1]+'|'+st+'|'+(t.includes('제출 초안')?'draft':'')+'|'+(/빌드를 선택해야/.test(t)?'nobuild':'')})()
JS
)
STAMP=$(date +%Y%m%d_%H%M); REPORT="$CONSOLE_REPORT_DIR/iOS상태_$STAMP"; rm -f "$REPORT.links"
ROWS=(); NOVER=()   # ROWS: shop|이름|앱ID|대상버전|raw버전|raw상태|단계|메모
n=0; TOTAL=${#SHOPS[@]}
for S in "${SHOPS[@]}"; do
  n=$((n+1)); [ $n -gt 1 ] && sleep "${GAP:-4}"   # Apple 이 화면을 연달아 열면 오류 화면을 띄워서 샵 사이에 간격 (GAP=초)
  IFS='|' read -r NAME APPID < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys,re
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print(r["app_name(최종)"]+"|"+re.sub(r"\D","",r["ios_store_id"])); break
PYEOF
)
  if [ "$ALL" = 1 ] && [ $# -eq 0 ] && [[ "$WAITA" == *" $S "* ]]; then
    printf '(%s/%s) %-18s asset 대기(CS) — 조회 생략\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|${NAME:-$S}|$APPID||||asset 대기(CS)|이미지(아이콘·스플래시) 아직 안 옴"); continue; fi
  PL="$OUT/new_$S/$S/ios/Runner/Info.plist"; TV=""
  [ -f "$PL" ] && TV=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL" 2>/dev/null)
  if [ -z "$APPID" ]; then printf '(%s/%s) ❌ %s — iOS 앱 없음/CSV 에 없음\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|${NAME:-$S}||$TV|||iOS 없음|CSV 에 iOS 스토어 ID 없음"); continue; fi
  goto "https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight"
  OPENED=0
  for TRY in 1 2; do
    waitjs "location.pathname.includes('/apps/$APPID/')&&/iOS 앱\\s*버전\\s*[0-9.]+/.test(document.body.innerText)" 35 && { OPENED=1; break; }
    sleep 3; goto "https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight"   # Apple 화면 오류가 가끔 나서 한 번 더
  done
  if [ $OPENED = 0 ]; then
    printf '(%s/%s) ❌ %s — 화면이 안 열림\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|$NAME|$APPID|$TV|||?|화면이 안 열림(로그인/권한?)"); continue; fi
  sleep 2
  IFS='|' read -r RV RS DR NB < <(tjs "$READJS")
  STAGE="?"; MEMO=""
  case "$RS" in
    *제출\ 준비\ 중*) STAGE="② 준비 중(제출 전)"; [ "$NB" = nobuild ] && MEMO="빌드 미선택 → ios_prep.sh $S" || MEMO="ios_prep.sh $S 후 → ios_age.sh $S 로 [심사에 추가]" ;;
    *심사\ 준비됨*)  STAGE="③ 제출 초안"; MEMO="직접 [심사를 위해 제출]" ;;
    *심사\ 대기*)    STAGE="④ 심사 대기" ;;
    *심사\ 중*)      STAGE="⑤ 심사 중" ;;
    *통과하지*|*거부*|*거절*) STAGE="⚠ 거부됨"; MEMO="거부 사유 확인 후 수정·재제출 (직접)" ;;
    *취소*)          STAGE="⚠ 취소됨"; MEMO="심사 요청이 취소됨 — 다시 제출 필요" ;;
    *승인*|*출시\ 대기*|*배포\ 대기*|*Pending*) STAGE="⑥ 심사 통과(출시 대기)"; MEMO="직접 [이 버전 출시]" ;;
    *배포\ 준비됨*)
      if [ -n "$TV" ] && [ "$RV" = "$TV" ]; then STAGE="⑦ 출시 완료"
      else STAGE="⓪ 새 버전 없음"; MEMO="현재 $RV 배포 중${TV:+ · 올릴 버전 $TV}"; [ -n "$TV" ] && NOVER+=("$S"); fi ;;
    *) MEMO="상태 문구 '$RS' 모름 — 화면 확인" ;;
  esac
  if [ "$STAGE" = "⚠ 거부됨" ]; then   # 거부난 샵만: 거부 사유 화면('제출 보기' 링크)으로 바로 가는 주소를 따로 기록
    RH=$(tjs "(()=>{const e=[...document.querySelectorAll('a')].find(x=>x.innerText.trim()==='제출 보기');return e?e.getAttribute('href'):''})()")
    case "$RH" in /*) RH="https://appstoreconnect.apple.com$RH";; "") RH="https://appstoreconnect.apple.com/apps/$APPID/distribution/ios/version/inflight";; esac
    echo "$S|$RH" >> "$REPORT.links"
  fi
  case "$STAGE" in "?"*) MK="❌";; "⚠"*) MK="";; *) MK="✅";; esac   # 통합툴이 '판정 없음'으로 읽지 않게: 읽었으면 ✅, 거부·취소는 ⚠, 못 읽으면 ❌
  printf '(%s/%s) %s %-18s %-22s 화면 %s %s\n' "$n" "$TOTAL" "$MK" "$S" "$STAGE" "$RV" "$RS"
  ROWS+=("$S|$NAME|$APPID|$TV|$RV|$RS|$STAGE|$MEMO")
done

# ⓪ 인 샵: TestFlight 에 올릴 버전 빌드가 이미 있는지 (읽기만)
if [ ${#NOVER[@]} -gt 0 ] && [ "${TF:-1}" != 0 ]; then
  echo; echo "▶ 새 버전이 없는 ${#NOVER[@]}개 샵 — TestFlight 에 올릴 빌드가 있는지 확인"
  TFR=$(TF_MACHINE=1 bash "${TF_CHECK_SCRIPT:-/dev/null}" "${NOVER[@]}" 2>/dev/null | grep '^@@')
  NEW=()
  for r in "${ROWS[@]}"; do
    IFS='|' read -r s nm aid tv rv rs st memo <<<"$r"
    if [ "$st" = "⓪ 새 버전 없음" ]; then
      L=$(grep -F "@@$s|" <<<"$TFR" | head -1)
      case "$L" in
        *"|EXISTS|"*)  st="① 빌드만 업로드(버전 미생성)"; memo="TestFlight 에 $tv 빌드 있음 → ios_prep.sh $s" ;;
        *"|MISSING|"*) memo="$memo · TestFlight 에도 $tv 빌드 없음 → archive.sh 업로드" ;;
        *) memo="$memo · TestFlight 확인 못 함" ;;
      esac
    fi
    NEW+=("$s|$nm|$aid|$tv|$rv|$rs|$st|$memo")
  done
  ROWS=("${NEW[@]}")
fi

# 출력 (시트 순서 = SHOPS 순서) — CSV / 시트 붙여넣기 TSV / 요약
printf '%s\n' "${ROWS[@]}" > "$REPORT.rows"
python3 - "$REPORT" "$ORDER" <<'PYEOF'
import sys,csv,collections
base=sys.argv[1]; rows=[l.rstrip("\n").split("|") for l in open(base+".rows",encoding="utf-8")]
import os
links=dict(l.rstrip("\n").split("|",1) for l in open(base+".links",encoding="utf-8")) if os.path.exists(base+".links") else {}   # 거부난 샵 → 거부 사유 화면 주소
with open(base+".csv","w",newline="",encoding="utf-8-sig") as f, open(base+"_시트붙여넣기.tsv","w",encoding="utf-8") as g:
    w=csv.writer(f); w.writerow(["순서","shop_id","앱 이름","올릴 버전","화면 버전","화면 상태","단계","메모","URL","거부 확인 링크"])
    for i,(s,nm,aid,tv,rv,rs,st,memo) in enumerate(rows,1):
        url=f"https://appstoreconnect.apple.com/apps/{aid}/distribution/ios/version/inflight" if aid else ""
        w.writerow([i,s,nm,tv,rv,rs,st,memo,url,links.get(s,"")]); g.write(f"{st}\t{url}\n")
# 시트 전체 순서에 맞춘 붙여넣기 파일(조회 안 한 샵은 빈 칸) — 시트의 '상태 | URL' 두 칸 첫 줄에 그대로 붙여넣기
res={r[0]:r for r in rows}
with open(base+"_시트전체순서.tsv","w",encoding="utf-8") as h:
    for sid in [l.strip() for l in open(sys.argv[2],encoding="utf-8") if l.strip() and not l.startswith("#")]:
        r=res.get(sid)
        h.write((f"{r[6]}\t"+(f"https://appstoreconnect.apple.com/apps/{r[2]}/distribution/ios/version/inflight" if r[2] else "")) if r else "\t")
        h.write("\n")
try:
    import openpyxl
    from openpyxl.styles import Font
    wb=openpyxl.Workbook(); hdr=["순서","shop_id","앱 이름","올릴 버전","화면 버전","화면 상태","진행사항","메모","URL","거부 확인 링크"]
    def sheet(title,items,first=False):
        ws=wb.active if first else wb.create_sheet()
        ws.title=title[:31]; ws.append(hdr)
        for c in ws[1]: c.font=Font(bold=True)
        for i,r in items:
            url=f"https://appstoreconnect.apple.com/apps/{r[2]}/distribution/ios/version/inflight" if r[2] else ""
            ws.append([i,r[0],r[1],r[3],r[4],r[5],r[6],r[7],url,links.get(r[0],"")])
        for col,wd in zip("ABCDEFGHIJ",(6,16,22,9,9,18,26,50,60,60)): ws.column_dimensions[col].width=wd
        ws.freeze_panes="A2"
    byid={r[0]:r for r in rows}
    order=[l.strip() for l in open(sys.argv[2],encoding="utf-8") if l.strip() and not l.startswith("#")]
    allit=[(i,byid[s]) for i,s in enumerate(order,1) if s in byid] if len(rows)>1 else list(enumerate(rows,1))
    sheet("전체",allit,True)
    for st in sorted({r[6] for _,r in allit}):
        sheet(f"{st}({sum(1 for _,r in allit if r[6]==st)})".translate(str.maketrans("/?*:[]\\","·？＊：（）＼")),[(i,r) for i,r in allit if r[6]==st])
    wb.save(base+".xlsx"); print(" 📊 엑셀(전체+진행사항별 시트):",base+".xlsx")
except ImportError:
    pass
c=collections.Counter(r[6] for r in rows)
print("\n──────── 요약 ────────")
for k in sorted(c): print(f" {k}: {c[k]}")
PYEOF
rm -f "$REPORT.rows" "$REPORT.links"
echo; echo " 📄 CSV: $REPORT.csv"; echo " 📋 시트 붙여넣기(조회한 샵만): ${REPORT}_시트붙여넣기.tsv"; echo " 📋 시트 붙여넣기(시트 전체 순서, 빈 칸 포함): ${REPORT}_시트전체순서.tsv"
chrome_close_window "$W"
