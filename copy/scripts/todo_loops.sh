#!/usr/bin/env bash
# todo_loops.sh — 이미지 스왑까지 끝난 샵 중 "폰 설치 또는 콘솔(Analytics)이 아직인 샵"을 기종별 for 문으로 만들어 줌 (읽기만 함)
#   기준: 엑셀 폰 테스트 칸이 O/보류/X/iOS 배포X 가 아니고, 콘솔 PASS 로그(app_open+screen, ❌ 없음)가 없는 샵
#   엑셀이 빈칸인데 로그는 PASS 인 샵은 "엑셀 O 후보"로 따로 보여 줌
#   사용: bash $SCRIPTS_DIR/todo_loops.sh     (엑셀 다른 경로: XLSX=... )
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
export SCRIPTS_DIR LOG_DIR ASSETS_DIR ASSETS_DONE_DIR
export XLSX="${XLSX:-$SHEET_XLSX}"
[ -d "$LOG_DIR" ] || { echo "❌ 작업 폴더 확인 (config.env 의 LOG_DIR): $LOG_DIR 없음"; exit 1; }
[ -f "$XLSX" ] || { echo "❌ 엑셀 없음: $XLSX"; exit 1; }
python3 - <<'PY'
import os,sys,glob,re,collections
sys.path.insert(0,os.environ["SCRIPTS_DIR"])
from xlsx_min import read_xlsx
LOG=os.environ["LOG_DIR"]; S=os.environ["SCRIPTS_DIR"]; AS=os.environ["ASSETS_DIR"]; AD=os.environ["ASSETS_DONE_DIR"]
rows=read_xlsx(os.environ["XLSX"])["계획"]; h=list(rows[0]); rows=[r+[""]*(len(h)-len(r)) for r in rows[1:] if r]
g=lambda r,c:(r[h.index(c)] or "")
ok=collections.defaultdict(set)
for f in glob.glob(LOG+"/analytics_*_*_*.txt"):
    m=re.match(r"analytics_(.+)_(android|ios)_\d+-\d+\.txt$",os.path.basename(f))
    if not m: continue
    t=open(f,encoding="utf-8",errors="ignore").read()
    if "app_open" in t and "Analytics screen" in t and "❌ Analytics" not in t: ok[m.group(2)].add(m.group(1))
swapped=(set(os.listdir(AS)) if os.path.isdir(AS) else set())|(set(os.listdir(AD)) if os.path.isdir(AD) else set())
for plat,col,name in (("android","폰 테스트(안드)","🤖 안드"),("ios","폰 테스트(iOS)","🍎 iOS")):
    todo=[];cand=[];skip=[]
    for r in rows:
        s=g(r,"shop_id"); v=g(r,col)
        if not (s in swapped or g(r,"이미지 스왑")=="O"): continue
        if v in ("O","보류","iOS 배포X","-"): continue
        if v=="X": skip.append(s); continue
        (cand if s in ok[plat] else todo).append(s)
    print(f"\n===== {name} =====")
    if todo:
        print("▶ 설치/콘솔 아직 (샵마다 앱을 눌러 본 뒤 Ctrl+C):")
        print(f"for s in {' '.join(todo)}; do bash {S}/analytics.sh {plat} $s; done")
    else: print("▶ 해야 할 것 없음")
    if cand: print(f"✅ 로그는 PASS 인데 엑셀 `{col}` 이 빈칸 (O 후보): {' '.join(cand)}")
    if skip: print(f"· X 로 표시된 샵(로그인 등 문제, 건너뜀): {' '.join(skip)}")
PY
