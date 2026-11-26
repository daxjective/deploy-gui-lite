#!/usr/bin/env python3
"""make_batch_csv.py <exact|contains> <원본 shops.csv> <대상 current.csv> 샵ID...

선택한 샵 줄을 shops.csv 에서 뽑아 batches/current.csv 를 준비한다.
  exact    : current.csv 를 선택한 샵만으로 교체 (run_batch 처럼 CSV 전체를 도는 스크립트용)
  contains : 이미 다 들어 있으면 그대로 두고, 빠진 샵만 뒤에 추가 (다른 줄은 유지)
바꾸기 전에 current.csv.bak_<시각> 로 백업한다. 못 찾는 샵이 있으면 아무것도 쓰지 않고 종료 코드 1.
"""
import csv
import shutil
import sys
from datetime import datetime
from pathlib import Path

mode, src, dst, ids = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4:]

with open(src, encoding="utf-8-sig", newline="") as f:
    rd = csv.DictReader(f)
    fields = rd.fieldnames
    by_id = {r["shop_id"]: r for r in rd}

missing = [s for s in ids if s not in by_id]
for s in ids:
    print(f"  {'❌' if s in missing else '✅'} {s}: " + ("shops.csv 에 없음" if s in missing else "shops.csv 에서 찾음"))
if missing:
    print(f"❌ shops.csv 에 없는 샵 {len(missing)}개 → current.csv 는 건드리지 않음")
    sys.exit(1)

cur = []
if dst.exists():
    with open(dst, encoding="utf-8-sig", newline="") as f:
        cur = list(csv.DictReader(f))
have = {r["shop_id"] for r in cur}

if mode == "contains" and all(s in have for s in ids):
    print(f"ℹ {dst.name} 에 이미 모두 있음 → 그대로 둠")
    sys.exit(0)

rows = [by_id[s] for s in ids] if mode == "exact" else cur + [by_id[s] for s in ids if s not in have]
if dst.exists():
    bak = dst.with_name(f"{dst.name}.bak_{datetime.now():%Y%m%d-%H%M%S}")
    shutil.copy2(dst, bak)
    print(f"ℹ 백업: {bak.name}")
with open(dst, "w", encoding="utf-8", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fields)
    w.writeheader()
    w.writerows(rows)
print(f"✅ {dst.name} 준비 완료 ({len(rows)}줄, 방식 {mode})")
