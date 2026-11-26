"""경로·값 설정 (GUI 쪽). scripts/_config.sh 와 같은 규칙으로 config.env 를 읽고 쓴다.

값을 정하는 순서(위가 이김): 환경변수 > config.env > 기본값(DATA_DIR 아래)
config.env 위치: 환경변수 DEPLOY_CONFIG, 없으면 이 폴더의 한 칸 위(copy/config.env)
상대 경로는 config.env 가 있는 폴더 기준. 한 줄 형식 KEY=값 ( # 로 시작하면 설명 ).
GUI 의 [⚙ 설정] 버튼이 이 모듈의 load()/save() 를 쓴다. 표준 라이브러리만 사용."""
import os
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent

# (키, 설명, 경로인지)  — 설정 창에 이 순서로 보인다
FIELDS = [
    ("DATA_DIR", "작업 폴더 (아래 폴더들의 기준)", True),
    ("CURRENT_CSV", "이번에 만들 샵 목록 (batches/current.csv)", True),
    ("ASSETS_DIR", "샵별 icon.png, splash.png 폴더", True),
    ("OUT_DIR", "만들어진 샵 프로젝트 폴더 (new_<샵>/<샵>)", True),
    ("LOG_DIR", "실행 기록 폴더", True),
    ("LIST_CSV", "전체 샵 목록(판정 포함) csv", True),
    ("HOLD_CSV", "업로드 보류 샵 csv", True),
    ("SHOPS_CSV", "샵별 빌드 입력 값(9칸) csv", True),
    ("SHEET_XLSX", "진행 관리 엑셀", True),
    ("TEMPLATE_DIR", "샵 앱의 원본 템플릿 프로젝트", True),
    ("LIVE_APPS_DIR", "스토어에 나가 있는 기존 앱 폴더들(선택)", True),
    ("SCRIPTS_DIR", "스크립트 폴더 (비우면 copy/scripts)", True),
    ("TEMPLATE_NAME", "템플릿 안에서 샵 아이디로 바뀔 글자", False),
    ("PKG_PREFIX", "안드로이드 패키지 앞부분", False),
    ("LINK_DOMAIN", "딥링크 도메인", False),
    ("KEYSTORE_PATH", "안드로이드 서명 키 파일", True),
    ("APPLE_TEAM_ID", "Apple 개발자 팀 ID", False),
    ("ADB_PATH", "adb 실행 파일", True),
    ("GALAXY_IP_FILE", "무선 연결할 폰 IP 를 적어 두는 파일", True),
    ("TEST_ANDROID_MODEL", "테스트 안드 폰 모델명 (adb shell getprop ro.product.model)", False),
    ("TEST_IPHONE_ID", "테스트 아이폰 기기 ID (flutter devices)", False),
    ("CONSOLE_PACK", "콘솔 자동화 팩 (선택 기능): 1 이면 '콘솔 자동화(선택)' 단계가 보임", False),
]
KEYS = [k for k, _, _ in FIELDS]


def config_path():
    return Path(os.environ.get("DEPLOY_CONFIG") or ROOT / "config.env")


def _abs(v, base):
    if not v:
        return ""
    v = os.path.expanduser(v)
    if os.path.isabs(v) or re.match(r"^[A-Za-z]:[\\/]", v):
        return v
    return str((base / v).resolve())


def _expand(v, vals):
    return re.sub(r"\$\{(\w+)\}|\$(\w+)", lambda m: vals.get(m.group(1) or m.group(2), os.environ.get(m.group(1) or m.group(2), "")), v)


def read_file():
    """config.env 의 값 그대로 {키: 문자열} (환경변수는 섞지 않음)"""
    out = {}
    p = config_path()
    if not p.exists():
        return out
    for ln in p.read_text(encoding="utf-8").splitlines():
        ln = ln.rstrip("\r")
        if not ln.strip() or ln.lstrip().startswith("#") or "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        out[k.strip()] = v.strip()
    return out


def load():
    """모든 값을 계산한 {키: 문자열}. 환경변수 > config.env > 기본값"""
    base = config_path().parent
    raw = read_file()
    vals = {}
    for k in KEYS:
        if os.environ.get(k):
            vals[k] = os.environ[k]
        elif k in raw:
            vals[k] = _expand(raw[k], {**vals, **raw})
    data = _abs(vals.get("DATA_DIR", ""), base) or str((ROOT / "sample").resolve())
    vals["DATA_DIR"] = data
    for k, _, is_path in FIELDS:
        if is_path and vals.get(k):
            vals[k] = _abs(vals[k], base)
    d = Path(data)
    vals.setdefault("SCRIPTS_DIR", str(ROOT / "scripts"))
    vals.setdefault("CURRENT_CSV", str(d / "batches" / "current.csv"))
    vals.setdefault("ASSETS_DIR", str(d / "assets"))
    vals.setdefault("OUT_DIR", str(d / "out"))
    vals.setdefault("LOG_DIR", str(d / "logs"))
    vals.setdefault("LIST_CSV", str(d / "sheets" / "최종_전체187행.csv"))
    vals.setdefault("HOLD_CSV", str(d / "sheets" / "업로드_보류.csv"))
    vals.setdefault("SHOPS_CSV", str(d / "sheets" / "shops.csv"))
    vals.setdefault("SHEET_XLSX", str(d / "sheets" / "배포_관리.xlsx"))
    vals.setdefault("TEMPLATE_DIR", str(d / "template" / "apptemplate"))
    vals.setdefault("LIVE_APPS_DIR", str(d / "live_apps"))
    vals.setdefault("TEMPLATE_NAME", "apptemplate")
    vals.setdefault("PKG_PREFIX", "com.example")
    vals.setdefault("LINK_DOMAIN", "example.link")
    vals.setdefault("KEYSTORE_PATH", str(Path.home() / "keys" / "release.jks"))
    vals.setdefault("APPLE_TEAM_ID", "")
    vals.setdefault("ADB_PATH", str(Path.home() / "Library/Android/sdk/platform-tools/adb"))
    vals.setdefault("GALAXY_IP_FILE", str(Path.home() / ".android_test_ip"))
    vals.setdefault("TEST_ANDROID_MODEL", "SM-XXXX")
    vals.setdefault("TEST_IPHONE_ID", "")
    vals.setdefault("CONSOLE_PACK", "0")
    return vals


def apply_env(vals=None):
    """계산된 값을 환경변수로 내보내 하위 스크립트·galaxy.py 가 같은 값을 쓰게 한다."""
    vals = vals or load()
    for k, v in vals.items():
        os.environ.setdefault(k, v)
    os.environ.setdefault("DEPLOY_CONFIG", str(config_path()))
    return vals


def save(updates):
    """updates {키: 값} 을 config.env 에 반영 (다른 줄·설명은 그대로, 없는 키는 끝에 추가). 쓰기 전 .bak 백업."""
    p = config_path()
    lines = p.read_text(encoding="utf-8").splitlines() if p.exists() else []
    if p.exists():
        (p.parent / (p.name + ".bak")).write_text("\n".join(lines) + "\n", encoding="utf-8")
    seen = set()
    for i, ln in enumerate(lines):
        s = ln.strip()
        if not s or s.startswith("#") or "=" not in s:
            continue
        k = s.split("=", 1)[0].strip()
        if k in updates:
            lines[i] = f"{k}={updates[k]}"
            seen.add(k)
    for k, v in updates.items():
        if k not in seen:
            lines.append(f"{k}={v}")
    p.write_text("\n".join(lines) + "\n", encoding="utf-8")
