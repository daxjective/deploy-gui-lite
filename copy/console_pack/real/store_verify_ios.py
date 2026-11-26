#!/usr/bin/env python3
"""엑셀 'IOS 심사 통과'가 O 인 샵을 공개 App Store 정보(iTunes lookup, GET)와 대조한다. 읽기 전용.

사용:  python3 store_verify_ios.py <targets.tsv> <출력.csv>
  targets.tsv: shop_id \t AOS통과 \t IOS통과 \t 진행사항  (엑셀에서 뽑은 대상 목록)
판정:
  ✅ 출시됨      스토어 현재 버전 == 올리려던 버전(Info.plist)
  ⚠ 아직 미출시  스토어 버전 < 올리려던 버전 (심사 중·대기·미제출·초안일 수 있음, 이 도구로는 구분 못 함)
  ⚠ 버전 앞섬    스토어 버전 > Info.plist (plist 가 옛 것일 수 있음)
  ❌ 확인 못 함  앱 ID 없음, 조회 실패, plist 없음
출시 대기(Pending Developer Release) 는 공개 정보에 안 보이므로 ⚠ 아직 미출시 로 묶인다.
"""
import csv, json, os, plistlib, re, subprocess, sys, time
from datetime import datetime, timezone, timedelta

H = os.path.dirname(os.path.abspath(__file__))
CSV = os.environ["LIST_CSV"]
OUT = os.environ.get("OUT") or os.environ["OUT_DIR"]
KST = timezone(timedelta(hours=9))


def vt(v):
    return tuple(int(x) for x in re.findall(r"\d+", v or "")) or (0,)


def main(targets, outcsv):
    meta = {}
    for r in csv.DictReader(open(CSV, encoding="utf-8-sig")):
        meta.setdefault(r["shop_id"], r)
    rows = []
    for line in open(targets, encoding="utf-8"):
        p = line.rstrip("\n").split("\t")
        if len(p) < 3 or p[2] != "O":
            continue
        s = p[0]
        m = meta.get(s, {})
        name = m.get("app_name(최종)", s)
        aid = re.sub(r"\D", "", m.get("ios_store_id", ""))
        tv = ""
        pl = os.path.join(OUT, f"new_{s}", s, "ios", "Runner", "Info.plist")
        if os.path.exists(pl):
            try:
                tv = plistlib.load(open(pl, "rb")).get("CFBundleShortVersionString", "")
            except Exception:
                pass
        sv = sd = ""
        verdict = "❌ 확인 못 함"
        memo = ""
        if not aid:
            memo = "iOS 스토어 ID 없음"
        else:
            try:
                u = f"https://itunes.apple.com/lookup?id={aid}&country={os.environ.get('CONSOLE_STORE_COUNTRY', 'us')}"
                # 이 맥의 파이썬은 인증서 저장소가 없어 urllib 가 SSL 검증에 실패한다 → 검증은 끄지 않고 시스템 curl 사용
                d = json.loads(subprocess.run(["curl", "-sf", "--max-time", "20", u], capture_output=True, text=True, check=True).stdout)
                if d["resultCount"] == 0:
                    memo = "공개 App Store 에 없음(미출시 앱이거나 지역 제한)"
                else:
                    r = d["results"][0]
                    sv = r["version"]
                    sd = datetime.fromisoformat(r["currentVersionReleaseDate"].replace("Z", "+00:00")).astimezone(KST).strftime("%Y-%m-%d")
                    if not tv:
                        memo = "Info.plist 없음(올리려던 버전 모름)"
                    elif vt(sv) == vt(tv):
                        verdict = "✅ 출시됨"
                    elif vt(sv) < vt(tv):
                        verdict = "⚠ 아직 미출시"
                        memo = f"스토어 {sv}, 올리려던 {tv}"
                    else:
                        verdict = "⚠ 버전 앞섬"
                        memo = f"스토어 {sv} > plist {tv}"
            except Exception as e:
                memo = f"조회 실패 {type(e).__name__}"
            time.sleep(0.4)
        rows.append([s, name, p[3] if len(p) > 3 else "", tv, sv, sd, verdict, memo])
        print(f"{verdict:10s} {s:16s} 올릴 {tv or '-':6s} 스토어 {sv or '-':6s} {sd} {memo}")
    with open(outcsv, "w", newline="", encoding="utf-8-sig") as f:
        w = csv.writer(f)
        w.writerow(["shop_id", "앱 이름", "진행사항", "올리려던 버전(plist)", "스토어 현재 버전", "스토어 출시일(KST)", "판정", "메모"])
        w.writerows(rows)
    from collections import Counter
    print("\n요약", dict(Counter(r[6] for r in rows)), "총", len(rows))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
