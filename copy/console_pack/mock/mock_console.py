#!/usr/bin/env python3
"""콘솔 자동화 팩의 모의 실행. 크롬을 조작하지 않고, 실제 스크립트와 같은 ✅ ⚠ ❌ 형식으로 결과를 낸다.

입력은 목록 csv(LIST_CSV) 하나. 샵이 목록에 있는지, iOS 샵인지(ios_store_id), 스토어 링크가 있는지만 보고 판정한다.
아무것도 쓰지 않는다(파일 생성 없음). 결과를 바꿔 보고 싶으면 환경변수 CONSOLE_MOCK_RESULTS 에
"샵아이디:기능=ok|warn|fail" 을 쉼표로 이어 적는다.   예) demoshop01:ios_age=fail,demoshop02:ios_china=warn
표준 라이브러리만 쓴다."""
import csv
import os
import sys

FEATURE = sys.argv[1] if len(sys.argv) > 1 else ""
ARGS = sys.argv[2:]
LIST_CSV = os.environ.get("LIST_CSV", "")

OK_TEXT = {
    "ios_prep": "새 버전 · 빌드 선택 · 수출 규정 저장까지 (제출 직전에서 멈춤)",
    "ios_age": "연령 등급 질문 저장, 계산된 등급 4+ 확인",
    "ios_age_ads": "광고 질문이 '예' 로 저장됨",
    "ios_china": "중국 본토 질문 2개 '아니요' 저장",
    "ios_category": "기본 카테고리 저장 확인",
    "ios_privacy_price": "① 앱 개인정보 ② 가격 ③ 사용 가능 국가 저장",
    "ios_new_info": "설명 · 키워드 · 지원/마케팅 URL · 저작권 입력",
    "ios_review_info": "심사 연락처 정보 복사 후 다시 불러 확인",
    "play_prep": "새 버전 만들고 aab 업로드, 출시 노트 입력, 저장 (제출 직전에서 멈춤)",
    "play_setup": "앱 콘텐츠 선언 · 스토어 설정 · 스토어 등록정보 저장",
    "play_countries": "프로덕션 국가 '모든 국가/지역' 저장",
    "store_verify_asc": "올리려던 버전의 제출이 '심사 완료됨'",
}
IOS = {"ios_prep", "ios_age", "ios_age_ads", "ios_china", "ios_category", "ios_privacy_price", "ios_new_info", "ios_review_info", "ios_status", "store_verify_asc"}
STATES_ANDROID = ["⑦ 게시 완료", "④ 심사 중", "② 초안(제출 전)", "⑥ 심사 통과(게시 대기)"]
STATES_IOS = ["⑦ 출시 완료", "⑤ 심사 중", "③ 제출 초안(직접 제출 남음)", "⑥ 심사 통과(출시 대기)"]


def rows():
    if not LIST_CSV or not os.path.isfile(LIST_CSV):
        print(f"❌ 목록 csv 를 못 찾음: {LIST_CSV or '(LIST_CSV 가 정해지지 않음)'}")
        sys.exit(1)
    out = {}
    for r in csv.DictReader(open(LIST_CSV, encoding="utf-8-sig", newline="")):
        out.setdefault(r.get("shop_id", ""), r)
    return out


def override():
    d = {}
    for part in os.environ.get("CONSOLE_MOCK_RESULTS", "").split(","):
        if ":" in part and "=" in part:
            shop, rest = part.split(":", 1)
            feat, val = rest.split("=", 1)
            d[(shop.strip(), feat.strip())] = val.strip()
    return d


def verdict(shop, r, ov, ios_needed, needs_link=False):
    """(기호, 문구) — 실제 스크립트가 낼 법한 이유를 흉내 낸다"""
    forced = ov.get((shop, FEATURE))
    if r is None:
        return "❌", "CSV 에서 못 찾음"
    if forced == "fail":
        return "❌", "모의: 화면이 예상과 달라 멈춤 (설정한 결과)"
    if forced == "warn":
        return "⚠", "모의: 직접 확인이 필요함 (설정한 결과)"
    if ios_needed:
        if not (r.get("ios_store_id") or "").strip():
            return "⚠", "iOS 스토어 ID 가 비어 있음 → 이 샵은 iOS 건너뜀"
        if needs_link and not (r.get("App Store 링크") or "").strip():
            return "❌", "CSV 에서 App Store 링크를 못 찾음"
    if (r.get("최종 판정") or "").startswith("제외"):
        return "⚠", "목록에서 제외·보류로 표시된 샵"
    return "✅", OK_TEXT.get(FEATURE, "완료")


def parse_shop_domain(arg):
    shop, _, dom = arg.partition("=")
    return shop, dom.rstrip("/")


def main():
    if FEATURE in ("android_status", "ios_status"):
        status()
        return
    if FEATURE == "store_verify_ios":
        print("🧪 모의 실행에서는 store_verify_ios 가 하는 공개 스토어 조회를 하지 않습니다 (실제 모드에서만).")
        print("   입력 형식: python3 store_verify_ios.py <대상.tsv> <출력.csv>   (대상.tsv = 샵아이디, AOS통과, IOS통과, 진행사항 을 탭으로)")
        sys.exit(0)
    R = rows()
    ov = override()
    n = {"✅": 0, "⚠": 0, "❌": 0}
    shops = list(ARGS)
    if FEATURE == "play_setup":
        if len(shops) < 4:
            print("사용법: bash console.sh play_setup <shop_id> <https://도메인> <업체이메일> <업체전화>")
            sys.exit(1)
        items = [(shops[0], f"도메인 {shops[1]}")]
    elif FEATURE == "ios_review_info":
        if len(shops) < 2:
            print("사용법: bash console.sh ios_review_info <기준_shop_id> <대상_shop_id> [더 많은 대상 ...]")
            sys.exit(1)
        base, targets = shops[0], shops[1:]
        print(f"기준 샵: {base} (이 샵의 심사 연락처·로그인 필요 체크를 읽음, 비밀번호·아이디는 복사하지 않음)")
        items = [(t, "") for t in targets]
    elif FEATURE in ("ios_privacy_price", "ios_new_info"):
        if not shops:
            print("사용법: bash console.sh %s <shop_id>=<https://대표도메인> [더 많은 shop_id=도메인 ...]" % FEATURE)
            sys.exit(1)
        items = [(parse_shop_domain(a)[0], parse_shop_domain(a)[1]) for a in shops]
    else:
        if not shops:
            print("사용법: bash console.sh %s <shop_id> [더 많은 shop_id ...]" % FEATURE)
            sys.exit(1)
        items = [(a, "") for a in shops]
    ios_needed = FEATURE in IOS
    for shop, dom in items:
        print(f"══ {shop} ══")
        r = R.get(shop)
        sym, why = verdict(shop, r, ov, ios_needed, needs_link=FEATURE not in ("store_verify_asc",) and ios_needed)
        if sym == "✅" and FEATURE in ("ios_privacy_price", "ios_new_info") and not dom:
            sym, why = "⚠", "대표 도메인을 안 줘서 URL 단계는 건너뜀 (나머지는 완료)"
        print(f"  {sym} {why}")
        n[sym] += 1
    print()
    print(f"======== 요약 ========  성공 {n['✅']} · 경고 {n['⚠']} · 실패 {n['❌']}   (모의 실행)")
    print("⛔ 심사 제출·게시 버튼은 누르지 않습니다. 남은 제출은 직접 하세요.")


def status():
    R = rows()
    ov = override()
    shops = list(ARGS) or [s for s, r in R.items() if s and (r.get("최종 판정") or "").startswith("배포 가능")]
    states = STATES_ANDROID if FEATURE == "android_status" else STATES_IOS
    n = {"✅": 0, "⚠": 0, "❌": 0}
    print("%s 단계 조회 (읽기만)" % ("Play 콘솔" if FEATURE == "android_status" else "App Store Connect"))
    for i, shop in enumerate(shops):
        r = R.get(shop)
        if r is None:
            print(f"  ❌ {shop}  CSV 에서 못 찾음")
            n["❌"] += 1
            continue
        if FEATURE == "ios_status" and not (r.get("ios_store_id") or "").strip():
            print(f"  ⚠ {shop}  iOS 스토어 ID 없음 → 조회 건너뜀")
            n["⚠"] += 1
            continue
        forced = ov.get((shop, FEATURE))
        if forced == "fail":
            print(f"  ❌ {shop}  모의: 화면이 안 열림 (로그인 확인)")
            n["❌"] += 1
            continue
        st = states[i % len(states)]
        sym = "✅" if st.startswith(("⑦", "⑥")) else "⚠"
        print(f"  {sym} {shop}  {st}")
        n[sym] += 1
    print()
    print(f"======== 요약 ========  성공 {n['✅']} · 경고 {n['⚠']} · 실패 {n['❌']}   (모의 실행)")


if __name__ == "__main__":
    main()
