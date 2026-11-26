"""버전 계산. 원본 verify_shops.sh 의 name_plus / exp_android / exp_ios 를 파이썬으로 옮김.
- 이름이 10 미만이면 10.0 으로 시작, 그 외는 +0.1
- 안드: 이름+0.1 / 빌드번호+1
- iOS: 빌드번호가 없거나 이름과 같으면 '이름+이름' 형태 (예 10.0+10.0 -> 10.1+10.1), 아니면 빌드번호+1
- 빈 값(그 플랫폼 없음)이나 형식이 깨진 값은 계산하지 않고 None"""
import re
from decimal import Decimal

VALID = re.compile(r"^\d+(\.\d+)?(\+\d+(\.\d+)?)?$")


def is_valid(v):
    return bool(VALID.match((v or "").strip()))


def name_plus(n):
    d = Decimal(n)
    if int(d) < 10:
        return "10.0"
    return str((d + Decimal("0.1")).quantize(Decimal("0.1")))


def _split(cur):
    n, _, b = cur.partition("+")
    return n, (b if _ else None)


def exp_android(cur):
    if not cur or not is_valid(cur):
        return None
    n, c = _split(cur)
    return f"{name_plus(n)}+{int(c or 0) + 1}"


def exp_ios(cur):
    if not cur or not is_valid(cur):
        return None
    n, b = _split(cur)
    nn = name_plus(n)
    if b is None or b == n:
        return f"{nn}+{nn}"
    return f"{nn}+{int(Decimal(b)) + 1}"


def pubspec_form(av):
    """안드 기대값 10.1+101 -> pubspec 에 적히는 10.1.0+101"""
    n, c = av.split("+")
    return f"{n}.0+{c}"
