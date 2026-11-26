"""샵 목록의 상태 열(검사 / 안드 콘솔 / iOS 콘솔)을 기록 파일에서 읽어 오는 부분. 화면과 무관해서 단독으로 시험할 수 있다.

읽기 전용이다. 읽는 곳은 LOG_DIR 아래 두 종류의 기록뿐이다.
  verify_<날짜>-<시각>.csv                    verify_shops.sh 가 남기는 결과 (열: shop_id,결과,실패수,실패 항목)
  analytics_<샵>_<android|ios>_<날짜>-<시각>.txt   analytics.sh 가 남기는 기록. 끝에 "# <샵> <os> PASS|FAIL ..." 판정 줄이 있다
같은 샵의 기록이 여러 개면 파일 이름의 날짜-시각이 가장 늦은 것 하나만 본다. 읽을 수 없는 파일은 건너뛴다.
"""
import csv
import re
from pathlib import Path

OK, FAIL, CHECK, NONE, SKIP = "✅", "❌", "⚠", "-", "생략"

VERIFY_NAME = re.compile(r"^verify_(\d{8}-\d{6})\.csv$")
CONSOLE_NAME = re.compile(r"^analytics_(.+)_(android|ios)_(\d{8}-\d{6})\.txt$")
VERDICT = re.compile(r"^#\s+(\S+)\s+(android|ios)\s+(PASS|FAIL)\b", re.M)


def _mark(word):
    return OK if word == "PASS" else FAIL if word == "FAIL" else CHECK


def latest_verify(log_dir):
    """{shop_id: 'PASS'|'FAIL'} 가장 최근 검사 결과. 최근 파일부터 보고 샵마다 처음 나온 값을 쓴다 (일부 샵만 돌린 검사도 있으므로)."""
    out = {}
    files = sorted((p for p in Path(log_dir).glob("verify_*.csv") if VERIFY_NAME.match(p.name)), key=lambda p: p.name, reverse=True)
    for p in files:
        try:
            with open(p, encoding="utf-8-sig", newline="") as f:
                for r in csv.DictReader(f):
                    sid, res = (r.get("shop_id") or "").strip(), (r.get("결과") or "").strip().upper()
                    if sid and res in ("PASS", "FAIL") and sid not in out:
                        out[sid] = res
        except (OSError, UnicodeDecodeError, csv.Error):
            continue
    return out


def latest_console(log_dir):
    """{(shop_id, os): 'PASS'|'FAIL'|'?'} 샵·OS 마다 가장 최근 기록 한 개의 판정. 판정 줄이 없으면 '?'(직접 확인)."""
    newest = {}
    for p in Path(log_dir).glob("analytics_*.txt"):
        m = CONSOLE_NAME.match(p.name)
        if not m:
            continue
        key = (m.group(1), m.group(2))
        if key not in newest or m.group(3) > newest[key][0]:
            newest[key] = (m.group(3), p)
    out = {}
    for key, (_, p) in newest.items():
        try:
            hits = [h for h in VERDICT.findall(p.read_text(encoding="utf-8", errors="replace")) if h[0] == key[0] and h[1] == key[1]]
        except OSError:
            continue
        out[key] = hits[-1][2] if hits else "?"
    return out


def android_only(list_csv, current_csv=None):
    """안드만 배포하는 샵의 아이디 집합. 전체 목록의 판정에 '안드만'이 있거나, 이번 배치 csv 에서 iOS 버전과 스토어 ID 가 둘 다 비어 있는 샵."""
    ids = set()
    try:
        with open(list_csv, encoding="utf-8-sig", newline="") as f:
            for r in csv.DictReader(f):
                if "안드만" in (r.get("최종 판정") or "") and r.get("shop_id"):
                    ids.add(r["shop_id"].strip())
    except (OSError, UnicodeDecodeError, csv.Error):
        pass
    if current_csv:
        try:
            with open(current_csv, encoding="utf-8-sig", newline="") as f:
                for r in csv.DictReader(f):
                    if r.get("shop_id") and not (r.get("ios_version") or "").strip() and not (r.get("ios_store_id") or "").strip():
                        ids.add(r["shop_id"].strip())
        except (OSError, UnicodeDecodeError, csv.Error):
            pass
    return ids


def pick_for_os(shops, os_, only_android=()):
    """OS 에 맞는 대상 샵. iOS 는 안드만 배포 샵을 뺀다. 목록의 iOS 칸 '생략'(build)과 추천 명령이 같은 기준(only_android)을 쓰게 하는 한 곳."""
    only = set(only_android or ())
    return [s for s in shops if s not in only] if os_ == "ios" else list(shops)


def relabel_why(why, shops, pick):
    """추천 문구 끝의 '(샵1, 샵2, ...)' 를 실제로 명령에 들어가는 샵(pick)으로 맞춘다. 문구와 명령의 샵 목록이 어긋나 보이지 않게."""
    old = "(" + ", ".join(shops) + ")"
    return why.replace(old, "(" + ", ".join(pick) + ")", 1) if old in why else why


def build(log_dir, shop_ids, only_android=()):
    """{shop_id: (검사, 안드 콘솔, iOS 콘솔)} 각 칸은 ✅ ❌ ⚠ - 생략 중 하나."""
    ver = latest_verify(log_dir)
    con = latest_console(log_dir)
    res = {}
    for sid in shop_ids:
        v = _mark(ver[sid]) if sid in ver else NONE
        a = _mark(con[(sid, "android")]) if (sid, "android") in con else NONE
        if sid not in pick_for_os([sid], "ios", only_android):   # 추천 명령과 같은 기준
            i = SKIP
        else:
            i = _mark(con[(sid, "ios")]) if (sid, "ios") in con else NONE
        res[sid] = (v, a, i)
    return res


# 열 머리글을 눌러 정렬할 때의 순서: 실패 → 직접 확인 → 기록 없음 → 생략 → 통과 (고칠 것이 위로 오게)
SORT_ORDER = {FAIL: 0, CHECK: 1, NONE: 2, SKIP: 3, OK: 4}
