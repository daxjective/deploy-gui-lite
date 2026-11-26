#!/usr/bin/env bash
#
# asset_unzip.sh — ~/Downloads/asset_날짜 안의 zip 을 한 번에 풀기
#
#  - .zip / .Zip 뿐 아니라 확장자가 없는 zip 도 찾아서 풂 (내용으로 판별)
#  - 한글 파일명이 깨지는 CP949 zip 도 정상 복원
#  - 이미 풀린 폴더가 있으면 건너뜀 (여러 번 실행해도 안전)
#  - 압축 안의 하위 폴더는 펴서 파일만 꺼냄, 원본 zip 은 건드리지 않음
#  - 이미 풀려 있는 '이름(샵ID)' 폴더(Finder 로 풀었거나 zip 이 없는 경우)도 --to-assets 로 assets/<샵ID>/ 에 배치
#
# 사용법:
#   bash asset_unzip.sh                          # ~/Downloads 에서 가장 최근 asset_* 폴더
#   bash asset_unzip.sh asset_1014               # 지정 (이름만 / 전체 경로 둘 다 가능)
#   bash asset_unzip.sh --dry-run                # 풀지 않고 무엇을 할지만 표시
#   bash asset_unzip.sh --to-assets              # 풀고 나서 assets/<샵ID>/icon.png·splash.png 로 복사
#   ASSETS_DST=/경로 bash asset_unzip.sh --to-assets
#
set -uo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
ASSETS_DST="${ASSETS_DST:-$ASSETS_DIR}"

DRYRUN=0; TO_ASSETS=0; TARGET=""
for a in "$@"; do
  case "$a" in
    --dry-run)   DRYRUN=1 ;;
    --to-assets) TO_ASSETS=1 ;;
    --*)         echo "알 수 없는 옵션: $a"; exit 2 ;;
    *)           TARGET="$a" ;;
  esac
done

if [ -z "$TARGET" ]; then
  TARGET=$(ls -dt "$DOWNLOADS"/asset_* 2>/dev/null | head -1)
  [ -z "$TARGET" ] && { echo "❌ $DOWNLOADS 에 asset_* 폴더가 없음"; exit 1; }
elif [ ! -d "$TARGET" ]; then
  TARGET="$DOWNLOADS/$TARGET"
fi
[ -d "$TARGET" ] || { echo "❌ 폴더 없음: $TARGET"; exit 1; }
if [ "$TO_ASSETS" = 1 ] && [ "$DRYRUN" = 0 ] && [ ! -d "$ASSETS_DST" ]; then
  echo "❌ 폴더 확인 (config.env 의 ASSETS_DIR): $ASSETS_DST 없음"; exit 1
fi

echo "📂 대상: $TARGET"
[ "$DRYRUN" = 1 ] && echo "   (dry-run — 아무것도 만들지 않음)"

HERE="$(cd "$(dirname "$0")" && pwd)"
python3 -I - "$TARGET" "$DRYRUN" "$TO_ASSETS" "$ASSETS_DST" "$LIST_CSV" <<'PY'
import os, re, sys, shutil, zipfile, unicodedata, subprocess

target, dry, to_assets, assets_dst, known_csv = sys.argv[1], sys.argv[2] == "1", sys.argv[3] == "1", sys.argv[4], sys.argv[5]
try:
    import csv
    KNOWN = {r["shop_id"] for r in csv.DictReader(open(known_csv, encoding="utf-8-sig"))}
except Exception:
    KNOWN = set()
n_ok = n_skip = n_fail = 0
handled = set()

def shop_id(name):
    """이름 안 괄호 속 글자(데모샵 (demoshop01)) → 없으면 확장자를 뗀 이름이 샵 목록의 아이디와 같을 때(demoshop01.zip)"""
    m = re.search(r"\(([A-Za-z0-9_.\-]+)\)", name)
    if m:
        return m.group(1)
    bare = re.sub(r"\.zip$", "", name, flags=re.I).strip(" _")
    return bare if bare in KNOWN else None

def img_size(path):
    try:
        out = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", path],
                             capture_output=True, text=True).stdout
        w = int(re.search(r"pixelWidth: (\d+)", out).group(1))
        h = int(re.search(r"pixelHeight: (\d+)", out).group(1))
        return w, h
    except Exception:
        return None

def classify(path):
    """1024x1024 정사각형 → icon, 세로로 긴 이미지 → splash. 못 정하면 None."""
    s = img_size(path)
    if not s: return None
    w, h = s
    if w == h: return "icon"
    if h > w * 1.5: return "splash"
    return None

def place(sid, files, entry):
    """icon(정사각형)·splash(세로로 긴 것)를 크기로 판별해 assets/<샵ID>/ 에 복사 (이미 있으면 덮어쓰지 않음)"""
    global n_fail
    if not sid:
        print("     ⚠ 샵ID(괄호 안)를 못 찾아 assets 복사 생략")
        return
    found = {}
    for f in files:
        if f.lower().endswith((".png", ".jpg", ".jpeg")):
            k = classify(f)
            if k and k not in found:
                found[k] = f
    missing = [k for k in ("icon", "splash") if k not in found]
    if missing:
        print(f"     ⚠ {sid}: {'/'.join(missing)} 를 크기로 판별 못 함 → 직접 확인")
    d = os.path.join(assets_dst, sid)
    for k, f in found.items():
        out = os.path.join(d, f"{k}.png")
        if os.path.exists(out):
            print(f"     ⏭ {sid}/{k}.png 이미 있음 (덮어쓰지 않음)")
            continue
        try:
            os.makedirs(d, exist_ok=True)
            if f.lower().endswith(".png"):
                shutil.copyfile(f, out)
            else:
                subprocess.run(["sips", "-s", "format", "png", f, "--out", out], capture_output=True)
        except PermissionError:
            print(f"     ❌ {sid}/{k}.png 쓰기 거부 — 터미널에 '이동식 볼륨/전체 디스크 접근' 권한 필요")
            n_fail += 1
            break
        print(f"     📥 {sid}/{k}.png")


def extract(zpath, dst):
    os.makedirs(dst, exist_ok=True)
    got = []
    with zipfile.ZipFile(zpath) as z:
        for i in z.infolist():
            if i.is_dir() or "__MACOSX" in i.filename: continue
            name = i.filename
            if not (i.flag_bits & 0x800):                 # UTF-8 플래그 없음 → CP949
                try:
                    name = name.encode("cp437").decode("cp949", errors="replace")
                except UnicodeEncodeError:                # 이미 올바른 유니코드 이름(확장 필드)
                    pass
            name = os.path.basename(name.replace("\\", "/"))
            if not name or name == ".DS_Store": continue
            out = os.path.join(dst, unicodedata.normalize("NFC", name))
            with z.open(i) as r, open(out, "wb") as w:
                shutil.copyfileobj(r, w)
            got.append(out)
    return got

for entry in sorted(os.listdir(target)):
    full = os.path.join(target, entry)
    if not os.path.isfile(full) or entry.startswith("."): continue
    if not zipfile.is_zipfile(full): continue

    stem = re.sub(r"\.zip$", "", entry, flags=re.I).rstrip("_ ").strip()
    dst = os.path.join(target, stem)
    if os.path.isfile(dst) or os.path.isdir(dst + "_풀림"):   # 확장자 없는 zip → 같은 이름 폴더 불가
        dst = dst + "_풀림"
    label = f"{entry} → {os.path.basename(dst)}/"

    if os.path.isdir(dst) and os.listdir(dst):
        print(f"⏭  건너뜀 (이미 풀림)  {label}"); n_skip += 1
        files = [os.path.join(dst, f) for f in sorted(os.listdir(dst)) if not f.startswith(".")]
    elif dry:
        print(f"🔎 풀 예정             {label}"); n_ok += 1
        continue
    else:
        try:
            files = extract(full, dst)
            print(f"✅ 풀림                {label}  ({len(files)}개)"); n_ok += 1
        except Exception as e:
            if os.path.isdir(dst) and not os.listdir(dst): os.rmdir(dst)   # 빈 폴더 정리
            print(f"❌ 실패                {label}  {e}"); n_fail += 1
            continue

    handled.add(os.path.basename(dst))
    if to_assets and not dry:
        place(shop_id(entry), files, entry)

# 이미 풀려 있는 폴더 ('이름(샵ID)' 모양, zip 으로 이번에 푼 것은 제외) — 이미지를 같은 규칙으로 배치
for entry in sorted(os.listdir(target)):
    full = os.path.join(target, entry)
    if not os.path.isdir(full) or entry.startswith(".") or entry in handled or entry.endswith("_풀림"):
        continue
    sid = shop_id(entry)
    if not sid:
        continue
    files = [os.path.join(full, f) for f in sorted(os.listdir(full)) if not f.startswith(".")]
    imgs = [f for f in files if f.lower().endswith((".png", ".jpg", ".jpeg"))]
    if not imgs:
        continue
    label = f"{entry}/ (이미 풀린 폴더, 이미지 {len(imgs)}개)"
    if dry:
        print(f"🔎 배치 예정            {label}" + (f" → assets/{sid}/" if to_assets else "  (--to-assets 로 배치)")); n_ok += 1
    elif to_assets:
        print(f"📂 이미 풀린 폴더       {label}"); n_ok += 1
        place(sid, files, entry)
    else:
        print(f"ℹ  이미 풀린 폴더       {label}  (--to-assets 로 assets/<샵>/ 에 배치)")

print(f"\n요약: 풀림 {n_ok} · 건너뜀 {n_skip} · 실패 {n_fail}")
PY
