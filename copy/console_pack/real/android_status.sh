#!/bin/bash
# 안드로이드(구글 플레이) 진행 상태 조사(읽기만) — 샵마다 Play 콘솔 '게시 개요'·'프로덕션' 화면 글자를 읽어 '어디까지 갔는지' 표·CSV·엑셀로 정리
#   bash android_status.sh                 (aab 빌드가 있는 샵만, 시트 순서대로)
#   ALL=1 bash android_status.sh           (시트 전체 샵 · 이미지 안 온 샵은 조회 없이 'asset 대기(CS)')
#   bash android_status.sh demoshop01 demoshop02   (골라서)
# 단계: ⓪ 새 버전 없음 → ② 초안(제출 전) → ③ 제출 대기(저장됨, 직접 [검토를 위해 변경사항 제출]) → ④ 심사 중
#       → ⑥ 심사 통과(게시 대기, 직접 [변경사항 게시]) → ⑦ 게시 완료   (⚠ 거부됨 / ? 모름)
# 결과: 터미널 표 + console_reports/안드상태_날짜_시각.csv · .xlsx(전체 + 진행사항별 시트, 거부난 샵만 '거부 확인 링크') · _시트전체순서.tsv(진행사항 ⇥ URL)
# 아무것도 바꾸지 않음: 화면을 열어 글자만 읽음. (제출·게시 버튼은 누르지 않음)
# 필요: 크롬 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' + Play 콘솔에 로그인된 크롬
H="$(cd "$(dirname "$0")" && pwd)"
source "$H/../_pack_env.sh"   # 경로·값 설정 (console_pack/_pack_env.sh)
CSV="$LIST_CSV"
ORDER="$CONSOLE_ORDER_FILE"
OUT=${OUT:-$OUT_DIR}
ASSETS=${ASSETS:-$ASSETS_DIR}
if [ $# -gt 0 ]; then SHOPS=("$@")
elif [ "$ALL" = 1 ]; then SHOPS=($(grep -v '^#' "$ORDER"))
else SHOPS=(); for s in $(grep -v '^#' "$ORDER"); do [ -f "$OUT/new_$s/$s/build/app/outputs/bundle/release/app-release.aab" ] && SHOPS+=("$s"); done; fi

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

# 게시 개요에서 읽을 것 → 'review,publish,submit,reject,mg' (해당하면 1)
IFS= read -r -d '' PUBJS <<'JS'
(()=>{const t=document.body.innerText, b=[...document.querySelectorAll('button')].map(x=>(x.innerText||'').trim());
 const f=(c)=>c?1:0;
 return [f(/검토 중인 변경사항/.test(t)), f(b.some(x=>/^변경사항 [0-9]+개 게시$/.test(x))), f(b.some(x=>/^검토를 위해 변경사항 [0-9]+개 제출$/.test(x))),
         f(/거부됨|거부되었|거절됨|거절되었|Rejected/.test(t)), f(/관리형 게시가 사용 중지됨/.test(t))].join(',')})()
JS
# 프로덕션 트랙 요약 → '요약|최신 출시 버전'
IFS= read -r -d '' TRKJS <<'JS'
(()=>{const t=document.body.innerText; const m=t.match(/최신 출시 버전:\s*([0-9]+)\s*\(([^)]+)\)/);
 const s=/\n초안\n|초안 버전|임시 저장/.test(t)?'draft':(/\n활성\n/.test(t)?'active':(/검토 중/.test(t)?'review':''));
 return s+'|'+(m?m[2]:'')})()
JS
STAMP=$(date +%Y%m%d_%H%M); REPORT="$CONSOLE_REPORT_DIR/안드상태_$STAMP"; rm -f "$REPORT.links"
ROWS=()
n=0; TOTAL=${#SHOPS[@]}
for S in "${SHOPS[@]}"; do
  n=$((n+1)); [ $n -gt 1 ] && sleep "${GAP:-3}"
  IFS='|' read -r NAME LINK < <(python3 -I - "$CSV" "$S" <<'PYEOF'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print(r["app_name(최종)"]+"|"+r["Play 링크"]); break
PYEOF
)
  BASE=$(echo "$LINK" | sed -E 's#(/app/[0-9]+).*#\1#')
  GR="$OUT/new_$S/$S/android/app/build.gradle"; TV=""
  [ -f "$GR" ] && TV=$(grep -m1 -oE 'versionName *= *"[^"]+"' "$GR" | sed 's/.*"\(.*\)"/\1/')
  if [ "$ALL" = 1 ] && [ $# -eq 0 ] && [[ "$WAITA" == *" $S "* ]]; then
    printf '(%s/%s) ✅ %-18s asset 대기(CS) — 조회 생략\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|${NAME:-$S}|$BASE||||asset 대기(CS)|이미지(아이콘·스플래시) 아직 안 옴"); continue; fi
  if [ -z "$BASE" ]; then printf '(%s/%s) ❌ %s — Play 링크가 CSV 에 없음\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|${NAME:-$S}||$TV|||?|CSV 에 Play 링크 없음"); continue; fi
  OPENED=0
  for TRY in 1 2; do   # 화면이 안 뜨는 일이 가끔 있어 한 번 더 (그 사이에 로그인 화면이 떠 있으면 직접 로그인해 두면 이어서 됨)
    goto "$BASE/publishing"
    waitjs "location.pathname.includes('$(echo "$BASE" | sed -E 's#.*/app/##')')&&/게시 개요/.test(document.body.innerText)&&/도움말/.test(document.body.innerText)" 40 && { OPENED=1; break; }
    sleep 3
  done
  if [ $OPENED = 0 ]; then printf '(%s/%s) ❌ %s — 화면이 안 열림\n' "$n" "$TOTAL" "$S"; ROWS+=("$S|$NAME|$BASE|$TV|||?|화면이 안 열림(로그인/권한?)"); continue; fi
  sleep 3
  IFS=',' read -r RV PB SB RJ MG < <(tjs "$PUBJS")
  STAGE="?"; MEMO=""; CUR=""
  if [ "$RJ" = 1 ]; then STAGE="⚠ 거부됨"; MEMO="거부 사유 확인 후 수정·재제출 (직접) — 거부 확인 링크 열기"; echo "$S|$BASE/publishing" >> "$REPORT.links"
  elif [ "$RV" = 1 ]; then STAGE="④ 심사 중"; MEMO="기다리기"
  elif [ "$PB" = 1 ]; then STAGE="⑥ 심사 통과(게시 대기)"; MEMO="직접 [변경사항 게시]"
  elif [ "$SB" = 1 ]; then STAGE="③ 제출 대기(저장됨)"; MEMO="직접 [검토를 위해 변경사항 제출]"
  else
    goto "$BASE/tracks/production"; waitjs "/프로덕션/.test(document.body.innerText)&&/도움말/.test(document.body.innerText)" 40; sleep 3
    IFS='|' read -r TS CUR < <(tjs "$TRKJS")
    case "$TS" in
      draft)  STAGE="② 초안(제출 전)"; MEMO="play_prep.sh $S 로 이어서 (또는 열린 초안 확인)" ;;
      active) if [ -n "$TV" ] && [ "$CUR" = "$TV" ]; then STAGE="⑦ 게시 완료"; else STAGE="⓪ 새 버전 없음"; MEMO="현재 ${CUR:-?} 게시 중${TV:+ · 올릴 버전 $TV}"; fi ;;
      review) STAGE="④ 심사 중"; MEMO="기다리기" ;;
      *) MEMO="프로덕션 상태 못 읽음 — 화면 확인" ;;
    esac
  fi
  [ "$MG" = 1 ] && MEMO="$MEMO · ⚠ 관리형 게시 '사용 중지'"
  case "$STAGE" in "?"*) MK="❌";; "⚠"*) MK="";; *) MK="✅";; esac
  printf '(%s/%s) %s %-18s %-22s 올릴 %s 게시중 %s\n' "$n" "$TOTAL" "$MK" "$S" "$STAGE" "${TV:--}" "${CUR:--}"
  ROWS+=("$S|$NAME|$BASE|$TV|${CUR}||$STAGE|$MEMO")
done

printf '%s\n' "${ROWS[@]}" > "$REPORT.rows"
python3 - "$REPORT" "$ORDER" <<'PYEOF'
import sys,csv,collections,os
base=sys.argv[1]; rows=[l.rstrip("\n").split("|") for l in open(base+".rows",encoding="utf-8")]
links=dict(l.rstrip("\n").split("|",1) for l in open(base+".links",encoding="utf-8")) if os.path.exists(base+".links") else {}
def url(r): return r[2]+"/tracks/production" if r[2] else ""
hdr=["순서","shop_id","앱 이름","올릴 버전","게시 중 버전","진행사항","메모","URL","거부 확인 링크"]
order=[l.strip() for l in open(sys.argv[2],encoding="utf-8") if l.strip() and not l.startswith("#")]
by={r[0]:r for r in rows}
allit=[(i,by[s]) for i,s in enumerate(order,1) if s in by] if len(rows)>1 else list(enumerate(rows,1))
def line(i,r): return [i,r[0],r[1],r[3],r[4],r[6],r[7],url(r),links.get(r[0],"")]
with open(base+".csv","w",newline="",encoding="utf-8-sig") as f:
    w=csv.writer(f); w.writerow(hdr)
    for i,r in allit: w.writerow(line(i,r))
with open(base+"_시트전체순서.tsv","w",encoding="utf-8") as h:
    for sid in order:
        r=by.get(sid); h.write((f"{r[6]}\t{url(r)}") if r else "\t"); h.write("\n")
try:
    import openpyxl
    from openpyxl.styles import Font
    wb=openpyxl.Workbook()
    def sheet(title,items,first=False):
        ws=wb.active if first else wb.create_sheet(); ws.title=title.translate(str.maketrans("/?*:[]\\","·？＊：（）＼"))[:31]; ws.append(hdr)
        for c in ws[1]: c.font=Font(bold=True)
        for i,r in items: ws.append(line(i,r))
        for col,wd in zip("ABCDEFGHI",(6,16,22,9,12,26,50,60,60)): ws.column_dimensions[col].width=wd
        ws.freeze_panes="A2"
    sheet("전체",allit,True)
    for st in sorted({r[6] for _,r in allit}): sheet(f"{st}({sum(1 for _,r in allit if r[6]==st)})",[(i,r) for i,r in allit if r[6]==st])
    wb.save(base+".xlsx"); print(" 📊 엑셀(전체+진행사항별 시트):",base+".xlsx")
except ImportError:
    pass
c=collections.Counter(r[6] for r in rows)
print("\n──────── 요약 ────────")
for k in sorted(c): print(f" {k}: {c[k]}")
PYEOF
rm -f "$REPORT.rows" "$REPORT.links"
echo; echo " 📄 CSV: $REPORT.csv"; echo " 📋 시트 붙여넣기(시트 전체 순서, 빈 칸 포함): ${REPORT}_시트전체순서.tsv"
chrome_close_window "$W"
