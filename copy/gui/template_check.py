#!/usr/bin/env python3
"""template_check.py <원본 템플릿 폴더> <out 폴더> [샵ID...]   (읽기만 함)

'정석'의 첫 단계: 원본 템플릿이 바뀐 뒤에 만든 샵인지 확인한다.
  - 템플릿에서 가장 최근에 바뀐 소스 파일(빌드 산출물·캐시 제외)의 시각을 구하고
  - out/new_<샵>/<샵>/.shop_build_done (없으면 폴더) 의 시각과 비교한다.
  - 샵이 템플릿보다 먼저 만들어졌으면 '옛 템플릿' → 새로 만들어야 하는 쪽
원본 템플릿은 읽기만 한다 (수정 금지).
"""
import os
import sys
from datetime import datetime

src, out, shops = sys.argv[1], sys.argv[2], sys.argv[3:]
SKIP = {"build", ".dart_tool", "Pods", ".git", "node_modules", ".gradle", ".idea", "DerivedData", ".symlinks", ".cxx", ".kotlin"}
KEEP_DIRS = {"lib", "android", "ios", "assets", "pubspec.yaml", "pubspec.lock", "firebase.json"}


def fmt(t):
    return datetime.fromtimestamp(t).strftime("%m/%d %H:%M")


newest = []
for top in sorted(os.listdir(src)):
    if top not in KEEP_DIRS:
        continue
    p = os.path.join(src, top)
    if os.path.isfile(p):
        newest.append((os.path.getmtime(p), p))
        continue
    for root, dirs, files in os.walk(p):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for f in files:
            if f == ".DS_Store":
                continue
            fp = os.path.join(root, f)
            try:
                newest.append((os.path.getmtime(fp), fp))
            except OSError:
                pass
if not newest:
    print("❌ 템플릿 소스를 못 읽음:", src)
    sys.exit(1)
newest.sort(reverse=True)
tmpl_t = newest[0][0]
print(f"템플릿: {src}")
print(f"  가장 최근에 바뀐 소스: {fmt(tmpl_t)}")
for t, p in newest[:3]:
    print(f"   · {fmt(t)}  {os.path.relpath(p, src)}")
print()

ok = old = missing = 0
for s in shops:
    dest = os.path.join(out, f"new_{s}", s)
    print(f"══ {s}")
    if not os.path.isdir(dest):
        missing += 1
        print(f"  ✅ {s}: 프로젝트가 아직 없음 → 새로 만들면 최신 템플릿으로 만들어져요")
        continue
    marker = os.path.join(dest, ".shop_build_done")
    t = os.path.getmtime(marker if os.path.exists(marker) else dest)
    if t >= tmpl_t:
        ok += 1
        print(f"  ✅ {s}: 최신 템플릿 반영됨 (만든 시각 {fmt(t)} ≥ 템플릿 변경 {fmt(tmpl_t)})")
    else:
        old += 1
        print(f"  ⚠ {s}: 옛 템플릿으로 만들어짐 (만든 시각 {fmt(t)} < 템플릿 변경 {fmt(tmpl_t)}) — 새 템플릿으로 다시 만들기 필요(--redo)")
print()
print("======== 요약 ========")
print(f"  최신 {ok} · 옛 템플릿 {old} · 아직 없음 {missing}  (총 {len(shops)})")
