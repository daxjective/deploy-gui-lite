"""버튼 ↔ 기존 스크립트 연결표. 새 로직 없이 명령만 조립한다 (제출·게시·발송 동작은 여기에 없다)."""
import os
import shlex
import sys
from dataclasses import dataclass, field
from pathlib import Path

from plain import EXAMPLE, PLAIN  # noqa: F401

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent                                   # copy/ 폴더 (config.env, scripts/ 가 있는 곳)
sys.path.insert(0, str(HERE))
import config as C  # noqa: E402

CFG = C.apply_env()                                  # config.env + 환경변수 → 계산된 경로, 하위 스크립트에도 환경변수로 전달
REPO = ROOT
D = Path(CFG["DATA_DIR"])                            # 작업 폴더
SD = Path(CFG["SCRIPTS_DIR"])                        # 스크립트 폴더
MDS = SD
CURRENT = Path(CFG["CURRENT_CSV"])
SHOPS_CSV = Path(CFG["SHOPS_CSV"])
LISTCSV = Path(CFG["LIST_CSV"])
HOLD_CSV = Path(CFG["HOLD_CSV"])                     # 올리면 안 되는 샵 (shop_id,reason,date) — archive.sh 도 같은 파일을 읽음
TEMPLATE = Path(CFG["TEMPLATE_DIR"])                 # 원본 템플릿 (읽기만, 수정 금지)
SHEET_XLSX = Path(CFG["SHEET_XLSX"])
OUT = Path(CFG["OUT_DIR"])
LOGS = Path(CFG["LOG_DIR"])
ASSETS = Path(CFG["ASSETS_DIR"])
PACK = ROOT / "console_pack"                         # 콘솔 자동화 팩 (선택 기능)
CONSOLE_ON = CFG.get("CONSOLE_PACK", "0") == "1"      # 설정 CONSOLE_PACK=1 일 때만 탭과 버튼이 생김
CONSOLE_TAB = "콘솔 자동화(선택)"


@dataclass
class Step:
    argv: list
    env: dict = field(default_factory=dict)
    cwd: str = str(ROOT)
    display: str = ""

    def shown(self):
        if self.display:
            return self.display
        pre = " ".join(f"{k}={shlex.quote(v)}" for k, v in self.env.items())
        return (pre + " " if pre else "") + shlex.join(self.argv)


@dataclass
class Action:
    key: str
    tab: str
    label: str
    desc: str
    build: callable                   # (ctx) -> [Step]
    shops: str = "none"               # none | some
    risk: str = "read"                # read(확인창 없음) | write | upload(강한 확인)
    drive: bool = True                # 작업 폴더 필요
    chrome: bool = False              # 크롬 자동 (Apple 이벤트 JS 허용 안내)
    batch_max: int = 5                # 이보다 많으면 경고
    warn: str = ""                    # 확인창에 덧붙일 주의
    precheck: callable = None         # (shops) -> (확인창에 덧붙일 줄들, 강한 확인 필요 여부)
    needs_os: bool = False            # Android/iOS 선택이 필요한 버튼 (그 줄에만 선택 토글이 나옴)
    ask: dict = None                  # 누르면 먼저 입력창을 띄움 {"title","help","prefill":(shops)->str,"lines":int} → 입력은 ctx["arg"]


def sh(script, *args, env=None, shell_dir=SD):
    return Step(["bash", str(shell_dir / script), *args], env=env or {})


def loop(script, pre_args, shops, shell_dir=SD, env=None):
    """한 번에 샵 하나만 받는 스크립트를 샵마다 차례로 돈다."""
    cmd = f'for s in "$@"; do echo; echo "──── $s ────"; bash {shlex.quote(str(shell_dir / script))} {" ".join(pre_args)} "$s"; done'
    shown = f"for s in {' '.join(shops)}; do bash {shell_dir / script} {' '.join(pre_args)} $s; done"
    return Step(["bash", "-c", cmd, "_", *shops], env=env or {}, display=shown)


def csv_step(ctx, mode):
    return Step([sys.executable, "-I", str(HERE / "make_batch_csv.py"), mode, str(SHOPS_CSV), str(CURRENT), *ctx["shops"]])


def galaxy_ip():
    try:
        return Path(CFG["GALAXY_IP_FILE"]).read_text().strip()
    except OSError:
        return ""


def _asset(ctx, *flags):
    folder = ctx.get("asset", "").strip()
    return [Step(["bash", str(MDS / "asset_unzip.sh"), *flags, *([folder] if folder else [])])]




def load_hold():
    """업로드 보류 샵 {shop_id: 이유}"""
    import csv
    try:
        with open(HOLD_CSV, encoding="utf-8-sig", newline="") as f:
            return {r["shop_id"]: r.get("reason", "") for r in csv.DictReader(f) if r.get("shop_id")}
    except OSError:
        return {}


def tested_info(shop):
    """이미 폰 테스트 단계를 하나라도 거친 샵인지 — logs 의 폰 설치·콘솔 기록 기준"""
    got = []
    logs = LOGS
    try:
        if any(logs.glob(f"analytics_{shop}_*.txt")):
            got.append("콘솔 확인 기록")
        for f in logs.glob("phone_*.txt"):
            try:
                if any(shop in ln and "설치OK" in ln for ln in f.read_text(encoding="utf-8", errors="ignore").splitlines()):
                    got.append("폰 설치 기록")
                    break
            except OSError:
                pass
    except OSError:
        pass
    return got


def template_mtime():
    """템플릿에서 가장 최근에 바뀐 소스 시각 (읽기만). template_check.py 와 같은 기준"""
    skip = {"build", ".dart_tool", "Pods", ".git", "node_modules", ".gradle", ".idea", "DerivedData", ".symlinks", ".cxx", ".kotlin"}
    keep = {"lib", "android", "ios", "assets", "pubspec.yaml", "pubspec.lock", "firebase.json"}
    best = 0
    try:
        for top in os.listdir(TEMPLATE):
            if top not in keep:
                continue
            p = os.path.join(TEMPLATE, top)
            if os.path.isfile(p):
                best = max(best, os.path.getmtime(p))
                continue
            for root, dirs, files in os.walk(p):
                dirs[:] = [d for d in dirs if d not in skip]
                for f in files:
                    if f != ".DS_Store":
                        try:
                            best = max(best, os.path.getmtime(os.path.join(root, f)))
                        except OSError:
                            pass
    except OSError:
        pass
    return best


def precheck_redo(shops):
    """정석(새 템플릿)로 다시 만들기 전 확인: 기존 폴더가 지워지는 샵 / 이미 테스트를 거친 샵"""
    exist = [s for s in shops if (OUT / f"new_{s}" / s).is_dir()]
    tested = {s: tested_info(s) for s in shops}
    tested = {s: v for s, v in tested.items() if v}
    lines = []
    built = []
    tm = template_mtime()
    for s in exist:
        proj = OUT / f"new_{s}" / s
        aab = list(proj.glob("build/app/outputs/bundle/release/*.aab"))
        mark = proj / ".shop_build_done"
        # 옛 소스로 만든 AAB 는 어차피 새 소스로 바뀌어야 하니 경고하지 않음 — 이미 새 소스인데 빌드까지 된 샵만 알림
        if aab and mark.exists() and mark.stat().st_mtime >= tm and max(f.stat().st_mtime for f in aab) > mark.stat().st_mtime:
            built.append(s)
    if built:
        lines.append(f"⚠ 이미 새 소스인데 이미지 교체·AAB 빌드까지 된 샵 ({len(built)}개): {', '.join(built)}")
        lines.append("   새로 만들면 그 빌드가 사라지고 이미지 교체부터 다시 해야 합니다 (이미지 교체 전 샵만 대상이면 [아니오] 후 빼 주세요).")
    if exist:
        lines.append(f"⚠ 기존 프로젝트 폴더를 삭제하고 새로 만듭니다 ({len(exist)}개): {', '.join(exist)}")
    if tested:
        lines.append("⛔ 이미 폰 테스트를 거친 샵이 있어요 — 기존 방식으로 이어가는 대상입니다:")
        lines += [f"   • {s}: {', '.join(v)}" for s, v in tested.items()]
        lines.append("   정말 이 샵들도 새 템플릿으로 다시 만들까요? (아니면 [아니오] 후 샵에서 빼 주세요)")
    return lines, bool(tested or built)


# ── 🌐 콘솔 자동화 팩 (선택 기능) ───────────────────────────────
def _console(feature, c, pre=()):
    return [Step(["bash", str(PACK / "console.sh"), feature, *pre, *c["shops"]], cwd=str(PACK))]


def _console_domain(feature, c):
    """'샵아이디=https://대표도메인' 줄들을 그대로 넘긴다 (입력창에서 받음)"""
    toks = [t for t in c.get("arg", "").split() if "=" in t] or [f"{s}=" for s in c["shops"]]
    return [Step(["bash", str(PACK / "console.sh"), feature, *toks], cwd=str(PACK))]


def _console_play_setup(c):
    toks = c.get("arg", "").split()
    return [Step(["bash", str(PACK / "console.sh"), "play_setup", *toks], cwd=str(PACK))]


def _domain_prefill(shops):
    return "\n".join(f"{s}=https://www.example.com" for s in shops)


def console_actions(add):
    T = CONSOLE_TAB
    w = "읽기만 합니다. 아무것도 바꾸지 않아요."
    ww = "⛔ 제출·게시 버튼은 누르지 않아요. 비어 있거나 맞지 않는 칸만 채웁니다. 모의 실행이면 크롬을 조작하지 않아요."
    add("console_android_status", T, "Play 콘솔 심사 단계 조회", "android_status — " + w,
        lambda c: _console("android_status", c), shops="some", risk="read", chrome=True, batch_max=999)
    add("console_ios_status", T, "App Store Connect 심사 단계 조회", "ios_status — " + w,
        lambda c: _console("ios_status", c), shops="some", risk="read", chrome=True, batch_max=999)
    add("console_store_verify_asc", T, "제출 이력으로 심사 완료 확인", "store_verify_asc — " + w,
        lambda c: _console("store_verify_asc", c), shops="some", risk="read", chrome=True, batch_max=20)
    add("console_ios_prep", T, "iOS 새 버전·빌드 선택·수출 규정", "ios_prep — " + ww,
        lambda c: _console("ios_prep", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_ios_age", T, "iOS 연령 등급 질문 입력", "ios_age — 질문에 코드에 들어 있는 답을 넣습니다 (실제 모드 전에 README 표 확인). " + ww,
        lambda c: _console("ios_age", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_ios_age_ads", T, "iOS 연령 등급 광고 질문만 예", "ios_age_ads — " + ww,
        lambda c: _console("ios_age_ads", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_ios_china", T, "iOS 중국 본토 규정 질문", "ios_china — " + ww,
        lambda c: _console("ios_china", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_ios_category", T, "iOS 기본 카테고리", "ios_category — 카테고리 코드는 console_values.env 의 CONSOLE_IOS_CATEGORY. " + ww,
        lambda c: _console("ios_category", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_ios_privacy_price", T, "iOS 앱 개인정보·가격·국가", "ios_privacy_price — 입력창에 '샵아이디=대표도메인' 을 한 줄씩. " + ww,
        lambda c: _console_domain("ios_privacy_price", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww,
        ask={"title": "대표 도메인", "help": "샵마다 한 줄: 샵아이디=https://대표도메인", "prefill": _domain_prefill, "lines": 6})
    add("console_ios_new_info", T, "iOS 설명·키워드·URL·저작권", "ios_new_info — 설명 txt 폴더 규칙은 README. " + ww,
        lambda c: _console_domain("ios_new_info", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww,
        ask={"title": "대표 도메인", "help": "샵마다 한 줄: 샵아이디=https://대표도메인", "prefill": _domain_prefill, "lines": 6})
    add("console_ios_review_info", T, "iOS 심사 연락처 복사", "ios_review_info — 선택한 샵 중 첫 번째가 기준, 나머지가 대상. 로그인 아이디·비밀번호는 복사하지 않아요. " + ww,
        lambda c: _console("ios_review_info", c), shops="some", risk="write", chrome=True, batch_max=5, warn=ww)
    add("console_play_prep", T, "Play 새 버전 만들고 aab 올리기", "play_prep — " + ww,
        lambda c: _console("play_prep", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)
    add("console_play_setup", T, "Play 신규 앱 선언·스토어 등록정보", "play_setup — 입력창에 '샵 https://도메인 이메일 전화' 한 줄. " + ww,
        _console_play_setup, shops="some", risk="write", chrome=True, batch_max=1, warn=ww,
        ask={"title": "Play 신규 앱 정보", "help": "한 줄로: 샵아이디 https://대표도메인 업체이메일 업체전화(+82…)",
             "prefill": lambda shops: (f"{shops[0]} https://www.example.com demo@example.com +820000000000" if shops else ""), "lines": 1})
    add("console_play_countries", T, "Play 프로덕션 모든 국가 선택", "play_countries — " + ww,
        lambda c: _console("play_countries", c), shops="some", risk="write", chrome=True, batch_max=3, warn=ww)


def get_actions():
    A = []
    add = lambda *a, **k: A.append(Action(*a, **k))

    # ── ① 재료 ───────────────────────────────────────────────
    add("asset_dry", "재료", "asset 풀기 미리보기 (dry-run)", "~/Downloads/asset_날짜 에서 풀 zip 목록만 보여줌. 폴더명은 아래 칸 (비우면 가장 최근)",
        lambda c: _asset(c, "--dry-run"), drive=False)
    add("asset_unzip", "재료", "asset 풀기 + assets/<샵> 배치", "zip 해제 → icon/splash 를 크기로 판별해 작업 폴더 assets/<샵>/ 에 복사 (이미 있으면 덮어쓰지 않음)",
        lambda c: _asset(c, "--to-assets"), risk="write")

    # ── ② 만들기 ──────────────────────────────────────────────
    add("csv_make", "만들기", "선택 샵 → batches/current.csv 준비", "shops.csv 에서 선택한 샵 줄을 뽑아 current.csv 를 교체 (이전 파일은 .bak_ 로 백업)",
        lambda c: [csv_step(c, "exact")], shops="some", risk="write", batch_max=999)
    add("make_nobuild", "만들기", "프로젝트 만들기 (복사·치환·Firebase, 빌드 없음)", "make_shops_v2.sh --no-build (current.csv 에 빠진 샵은 자동 추가)",
        lambda c: [csv_step(c, "contains"), sh("make_shops_v2.sh", "--no-build", *c["shops"], env={"CSV": str(CURRENT)})], shops="some", risk="write")
    add("template_check", "만들기", "최신 템플릿 반영 확인", "원본 템플릿이 바뀐 뒤에 만든 샵인지 읽기만 확인",
        lambda c: [Step([sys.executable, str(HERE / "template_check.py"), str(TEMPLATE), str(OUT), *c["shops"]])],
        shops="some", risk="read", batch_max=999)
    add("make_redo", "만들기", "최신 템플릿으로 샵 프로젝트 새로 만들기", "make_shops_v2.sh --redo --no-build — 기존 폴더를 지우고 최신 템플릿으로 다시 복사·치환·Firebase",
        lambda c: [csv_step(c, "contains"), sh("make_shops_v2.sh", "--redo", "--no-build", *c["shops"], env={"CSV": str(CURRENT)})],
        shops="some", risk="write", batch_max=5, precheck=precheck_redo,
        warn="out/new_<샵> 폴더가 삭제되고 최신 템플릿으로 다시 만들어집니다 (손으로 고친 것은 사라져요). 원본 템플릿 는 읽기만 합니다.")
    add("swap_dry", "만들기", "이미지 교체 미리보기 (dry-run)", "swap_assets.sh --dry-run — 파일만 복사, 아이콘 재생성·빌드 없음",
        lambda c: [csv_step(c, "contains"), sh("swap_assets.sh", "--dry-run", *c["shops"])], shops="some", risk="write", batch_max=10)
    add("swap_build", "만들기", "이미지 교체 + AAB 빌드", "swap_assets.sh --build (버전 그대로). 샵당 몇 분",
        lambda c: [csv_step(c, "contains"), sh("swap_assets.sh", "--build", *c["shops"])], shops="some", risk="write", batch_max=10)
    add("swap_bump", "만들기", "이미지 교체 + 빌드 + 버전 올리기", "swap_assets.sh --bump (버전 +0.1 / 코드 +1 후 CSV 기록)",
        lambda c: [csv_step(c, "contains"), sh("swap_assets.sh", "--bump", *c["shops"])], shops="some", risk="write", batch_max=10,
        warn="버전 번호가 올라갑니다 (+0.1 / +1).")
    add("run_batch", "만들기", "ig_ 기준 전체 빌드 (run_batch)", "current.csv 를 선택 샵으로 교체 → 만들기 → 이미지·빌드 → 검사 → 현황판",
        lambda c: [csv_step(c, "exact"), sh("run_batch.sh")], shops="some", risk="write", batch_max=10,
        warn="batches/current.csv 가 선택한 샵만으로 교체됩니다 (이전 파일은 .bak_ 백업).")

    # ── ③ 검사 ───────────────────────────────────────────────
    add("verify", "검사", "프로젝트 값 검사 (verify_shops)", "CSV 값이 파일에 제대로 들어갔는지 읽기만 검사",
        lambda c: [csv_step(c, "contains"), sh("verify_shops.sh", *c["shops"], env={"CSV": str(CURRENT)})], shops="some", risk="read", batch_max=20)
    add("ios_check", "검사", "iOS 서명·번들·버전·아이콘 확인", "ios_check.sh — Xcode 안 열고 터미널로 확인",
        lambda c: [sh("ios_check.sh", *c["shops"])], shops="some", risk="read", batch_max=20)
    add("icon_alpha_check", "검사", "iOS 아이콘 투명 픽셀 점검 (icon_alpha check)", "1024 아이콘에 실제 투명/반투명 픽셀이 있으면 Apple 업로드가 거부돼요 — 점검만 (아무것도 안 바꿈)",
        lambda c: [sh("icon_alpha.sh", "check", *c["shops"])], shops="some", risk="read", batch_max=999)
    add("icon_alpha_fix", "검사", "iOS 아이콘 투명 제거 (icon_alpha fix)", "알파 있는 샵만 흰 배경으로 합쳐 알파 제거 (원본은 out/_icon_알파_원본백업/ 에 보관)",
        lambda c: [sh("icon_alpha.sh", "fix", *c["shops"])], shops="some", risk="write", batch_max=20,
        warn="1024 아이콘 한 장만 고쳐요. 투명했던 부분은 흰색이 됩니다 (다른 색이 필요하면 이미지를 직접 교체).")
    add("swap_check", "검사", "이미지·AAB 상태 확인 (--check)", "swap_assets.sh --check — 아무것도 안 바꾸고 다음 명령만 안내",
        lambda c: [sh("swap_assets.sh", "--check", *c["shops"])], shops="some", risk="read", batch_max=20)

    # ── ④ 폰 테스트 ───────────────────────────────────────────
    add("phone_check", "폰 테스트", "폰 연결 확인 (갤럭시·아이폰)", "adb devices + devicectl — 설치 전에 먼저",
        lambda c: [Step(["bash", "-c",
                         'echo "── 🤖 갤럭시"; adb devices | grep -w device || echo "❌ 갤럭시 연결 안 됨 → [갤럭시 무선 연결]"; '
                         'echo "── 🍎 아이폰"; xcrun devicectl list devices 2>/dev/null | grep Test || echo "❌ 아이폰(Test) 안 보임 → 잠금 해제 + 같은 Wi-Fi, 케이블 한 번 꽂았다 빼기"'],
                        display="adb devices; xcrun devicectl list devices")], drive=False)
    GX = str(HERE / "galaxy.py")
    add("galaxy_connect", "폰 테스트", "갤럭시 무선 연결 (gc)", "저장된 IP 로 adb 연결 — 실패하면 원인을 진단하고 다음 버튼을 추천",
        lambda c: [Step([sys.executable, GX, "connect"], display="galaxy.py connect  (= gc)")], drive=False)
    add("galaxy_ip", "폰 테스트", "갤럭시 IP 저장 + 연결 (gip)", "폰 IP 가 바뀌었을 때: 새 IP 를 GALAXY_IP_FILE(설정) 에 저장하고 바로 연결",
        lambda c: [Step([sys.executable, GX, "setip", c.get("arg", "").strip()], display=f"galaxy.py setip {c.get('arg', '').strip()}  (= gip)")], drive=False, risk="write",
        ask={"title": "갤럭시 IP", "help": "폰 설정 → 연결 → Wi-Fi → 연결된 Wi-Fi ⚙ 의 IP 주소를 적어 주세요 (예: 192.168.68.134)", "prefill": lambda shops: galaxy_ip(), "lines": 1})
    add("galaxy_tcpip", "폰 테스트", "갤럭시 무선 모드 켜기 (gt) — 🔌 케이블 꽂고", "adb tcpip 5555 — 폰을 껐다 켠 뒤 무선 모드가 풀렸을 때 (케이블 필요)",
        lambda c: [Step([sys.executable, GX, "tcpip"], display="galaxy.py tcpip  (= gt)")], drive=False, risk="write",
        warn="🔌 케이블로 폰을 꽂은 상태에서만 됩니다. 끝나면 케이블을 빼고 [갤럭시 무선 연결].")
    add("galaxy_readip", "폰 테스트", "폰 IP 자동 읽기 (케이블)", "케이블 꽂은 폰의 Wi-Fi IP 를 읽어 GALAXY_IP_FILE(설정) 에 저장하고 연결 (IP 를 눈으로 안 봐도 됨)",
        lambda c: [Step([sys.executable, GX, "readip"], display="galaxy.py readip")], drive=False, risk="write",
        warn="🔌 케이블로 폰을 꽂은 상태에서만 됩니다. 읽은 IP 로 GALAXY_IP_FILE(설정) 를 바꿉니다.")
    add("galaxy_restart", "폰 테스트", "adb 서버 다시 시작", "adb kill-server && adb start-server — 포트는 열렸는데 연결이 안 붙을 때",
        lambda c: [Step([sys.executable, GX, "restart"], display="adb kill-server && adb start-server")], drive=False, risk="write")
    add("phone_install", "폰 테스트", "폰에 설치 + 실행 (phone.sh)", "선택한 OS 의 샵 앱을 연결된 폰에 설치 (콘솔 확인은 따로: CONSOLE=0)",
        lambda c: [sh("phone.sh", c["os"], *c["shops"], env={"CONSOLE": "0"})], shops="some", risk="write", batch_max=5)
    add("analytics", "폰 테스트", "콘솔(Analytics) 확인", "샵마다 앱을 열어 📊 로그 확인 → 다 눌러 본 뒤 입력줄에 엔터 → PASS/FAIL",
        lambda c: [loop("analytics.sh", [c["os"]], c["shops"])], shops="some", risk="write", batch_max=5)
    add("ios_rest", "폰 테스트", "iOS 콘솔 이어서 (PASS 안 난 샵만)", "ios_console_rest.sh — ios_shops.txt 중 아직인 샵을 차례로. 끊겨도 이어서",
        lambda c: [Step(["bash", str(MDS / "ios_console_rest.sh")])], risk="write")
    add("ios_profile", "폰 테스트", "iOS 서명 프로필 만들기", "phone.sh ios 가 Push 권한 오류로 실패할 때 (설정한 Apple 팀에 프로필이 생김)",
        lambda c: [sh("ios_profile.sh", *c["shops"])], shops="some", risk="write", batch_max=5,
        warn="회사 Apple 개발자 팀에 App ID·프로필이 새로 생깁니다.")
    add("retry_list", "폰 테스트", "콘솔 실패 샵 목록 보기", "retry.sh — 한 번도 PASS 가 없는 샵 목록만 (재실행은 위의 콘솔 확인 버튼으로)",
        lambda c: [sh("retry.sh", c["os"], env={"LIST": "1"})])

    # ── ⑤ 안드 배포 ───────────────────────────────────────────
    add("play_deploy", "안드 배포", "Google Play Console 수동 배포 도우미 (체크리스트)", "[준비 점검 아님] 샵마다 Google Play Console(프로덕션) 열기 + Finder 에 aab 선택 + 출시노트 클립보드 복사 + 손으로 할 단계 체크리스트 출력. 빌드번호가 Google Play Console 현재 버전 이하이면 ⚠. 자동화(play_prep)를 안 쓰고 직접 올릴 때용",
        lambda c: [loop("play_deploy.sh", [], c["shops"])], shops="some", risk="write", chrome=True, batch_max=3)

    # ── ⑥ iOS 배포 ────────────────────────────────────────────
    add("xcode", "iOS 배포", "Xcode 열기", "프로젝트 경로를 보여주고 Xcode 를 엶 (샵마다)",
        lambda c: [loop("xcode.sh", [], c["shops"])], shops="some", risk="write", batch_max=3)
    add("archive", "iOS 배포", "Archive (업로드 없음)", "archive.sh — Xcode Organizer 에 Archive 만 만듦",
        lambda c: [sh("archive.sh", *c["shops"])], shops="some", risk="write", batch_max=5)
    add("archive_upload", "iOS 배포", "Archive + App Store Connect 업로드", "UPLOAD=1 archive.sh — 확인창에서 예 하면 샵마다 질문 없이 바로 올림",
        lambda c: [sh("archive.sh", *c["shops"], env={"UPLOAD": "1", "ASSUME_YES": "1"})], shops="some", risk="upload", batch_max=5,
        warn="⛔ 실제 업로드입니다. 이 확인창에서 [예] 를 누르면 샵마다 다시 묻지 않고 바로 올립니다. (TestFlight 에 이미 있는 샵은 자동으로 건너뜀)")
    add("ios_deploy", "iOS 배포", "iOS 수동 배포 도우미 (체크리스트)", "[준비 점검 아님] 샵마다 App Store Connect 열기 + 올릴 버전·문구 출력 + 손으로 할 단계 체크리스트. 자동화(ios_prep)를 안 쓰고 직접 할 때용",
        lambda c: [loop("ios_deploy.sh", [], c["shops"])], shops="some", risk="write", chrome=True, batch_max=3)



    # ── 🧰 도구 ───────────────────────────────────────────────
    add("compare_icons", "도구", "아이콘 비교 (원본·스토어·새 빌드)", "배경별로 나란히 보는 HTML 을 엶",
        lambda c: [loop("compare_icons.sh", [], c["shops"])], shops="some", risk="read", batch_max=5)
    add("minsdk24", "도구", "minSdk 24 로 올리고 AAB 재빌드", "Google Play Console '지원 기기 감소' 오류 대응 (이미 만든 샵용)",
        lambda c: [sh("minsdk24.sh", *c["shops"])], shops="some", risk="write", batch_max=5)
    add("todo_phone", "도구", "끝난 것/아직인 것 — 폰 설치", "todo_check.sh phone <OS> <날짜> (읽기만, 다시 돌릴 명령도 만들어 줌)",
        lambda c: [sh("todo_check.sh", "phone", c["os"], c["date"], *c["shops"])], shops="some", risk="read", batch_max=999)
    add("todo_console", "도구", "끝난 것/아직인 것 — 콘솔", "todo_check.sh analytics <OS> <날짜>",
        lambda c: [sh("todo_check.sh", "analytics", c["os"], c["date"], *c["shops"])], shops="some", risk="read", batch_max=999)
    add("phone_todo", "도구", "설치 안 된 샵만 골라 다시 명령 만들기", "phone_todo.sh — 끊긴 뒤 남은 샵 (읽기만)",
        lambda c: [sh("phone_todo.sh", c["os"], *c["shops"])], shops="some", risk="read", batch_max=999)
    add("todo_loops", "도구", "폰 설치·콘솔이 아직인 샵 목록 (엑셀 기준)", "todo_loops.sh — 기종별 for 문을 만들어 줌 (읽기만)",
        lambda c: [sh("todo_loops.sh")])
    add("open_excel", "도구", "배포_관리.xlsx 열기 (xl)", "", lambda c: [Step(["open", str(SHEET_XLSX)])], drive=False)
    add("open_out", "도구", "빌드 결과 폴더 열기 (ot)", "", lambda c: [Step(["open", str(OUT)])])
    if CONSOLE_ON:
        console_actions(add)
    for a in A:
        a.needs_os = a.key in OS_KEYS
        a.label = ICON_PREFIX.get(a.key, "") + a.label
        p = PLAIN.get(a.key)
        if p:
            a.desc = p[1] + (f"\n\n언제: {p[2]}" if p[2] else "")
    return A


ICON_PREFIX = {**{k: "🤖 " for k in ("play_deploy", "minsdk24", "galaxy_connect", "galaxy_ip", "galaxy_tcpip", "galaxy_readip", "galaxy_restart")},
               **{k: "🍎 " for k in ("xcode", "archive", "archive_upload", "ios_deploy", "ios_check", "ios_profile")}}
OS_KEYS = {"phone_install", "analytics", "retry_list", "todo_phone", "todo_console", "phone_todo"}
TABS = ["재료", "만들기", "검사", "폰 테스트", "안드 배포", "iOS 배포", "도구"] + ([CONSOLE_TAB] if CONSOLE_ON else [])

# 버튼 옆에 보이는 한 줄 설명 (자세한 설명은 Action.desc — 버튼에 마우스를 올리면 아래 칸에 나옴)
SHORT = {
    "asset_dry": "풀 zip 목록만 보기 (안 풂)",
    "asset_unzip": "zip 풀고 assets/<샵> 에 배치",
    "csv_make": "선택 샵으로 current.csv 교체",
    "make_nobuild": "복사·치환·Firebase (빌드 없음)",
    "swap_dry": "이미지 파일만 복사해 보기",
    "swap_build": "아이콘·스플래시 교체 + AAB",
    "swap_bump": "교체 + 빌드 + 버전 올림",
    "run_batch": "만들기→교체·빌드→검사 한 번에",
    "verify": "CSV 값이 파일에 들어갔는지 검사",
    "ios_check": "서명·번들·버전·아이콘 확인",
    "swap_check": "이미지·AAB 최신인지 확인",
    "phone_check": "갤럭시·아이폰 연결 상태",
    "galaxy_connect": "저장된 IP 로 연결 (실패하면 진단)",
    "galaxy_ip": "새 IP 저장 + 연결",
    "galaxy_tcpip": "🔌 케이블 꽂고 무선 모드 켜기",
    "galaxy_readip": "🔌 폰 IP 를 자동으로 읽어 저장",
    "galaxy_restart": "adb 서버 껐다 켜기",
    "icon_alpha_check": "1024 아이콘 투명 픽셀 점검 (읽기만)",
    "icon_alpha_fix": "알파 있는 샵만 흰 배경으로 제거",
    "phone_install": "연결된 폰에 설치·실행",
    "analytics": "📊 로그 PASS/FAIL 확인",
    "ios_rest": "PASS 안 난 iOS 샵만 이어서",
    "ios_profile": "Push 권한 오류 시 프로필 생성",
    "retry_list": "한 번도 PASS 없는 샵 목록",
    "play_deploy": "직접 올릴 때: 콘솔·aab 열기+체크리스트",
    "xcode": "프로젝트 경로 + Xcode 열기",
    "archive": "Archive 만 (업로드 ❌)",
    "archive_upload": "⛔ Archive + 업로드 (확인창 한 번)",
    "ios_deploy": "직접 할 때: App Store Connect 열기+체크리스트",
    "compare_icons": "원본·스토어·새 빌드 아이콘 비교",
    "minsdk24": "minSdk 24 로 올리고 AAB 재빌드",
    "todo_phone": "폰 설치 끝난 것/남은 것",
    "todo_console": "콘솔 확인 끝난 것/남은 것",
    "phone_todo": "안 깔린 샵만 다시 돌릴 명령",
    "todo_loops": "엑셀 기준 남은 샵 for 문",
    "open_excel": "",
    "open_out": "",
}

# 단계 이름 → 한 줄 설명은 help_text.STEP_HELP
STEPS = ["시작", "정석"] + TABS
STEP_LABEL = {"시작": "🏁 시작 — 뭐부터?", "정석": "⭐ 정석 배포 (여러 샵)", "재료": "① 재료", "만들기": "② 만들기", "검사": "③ 검사", "폰 테스트": "④ 폰 테스트",
              "안드 배포": "⑤ 🤖 안드로이드 배포", "iOS 배포": "⑥ 🍎 iOS 배포", "도구": "🧰 도구 (특이 기능)", CONSOLE_TAB: "🌐 콘솔 자동화 (선택)"}

# 시작 화면: 하려는 일 → 순서. (액션키, 메모)  액션키가 None 이면 사람이 하는 단계(글씨만)
SCENARIOS = [
    ("📦 업체에서 이미지(asset) zip 이 새로 왔다", [
        ("👥", "샵 선택 (이미지 교체를 아직 안 한 샵)"), ("make_redo", "소스가 바뀌었으니 최신 템플릿으로 프로젝트 새로 만들기 (교체 전 샵 전부)"),
        ("asset_dry", "먼저 미리보기 (안 풂)"), ("asset_unzip", "풀고 assets/<샵> 에 배치"),
        ("swap_dry", "이미지 교체 미리보기"), ("swap_build", "진짜 교체 + AAB"), ("verify", "검사"), ("phone_install", "폰에서 확인")]),
    ("🛠 샵 앱을 새로 만들어 빌드한다", [
        ("👥", "샵 선택"), ("run_batch", "만들기→교체·빌드→검사 한 번에"),
        ("verify", "결과 다시 확인"), ("phone_install", "폰 설치")]),
    ("📱 폰에서 앱을 테스트한다", [
        ("phone_check", "폰 연결부터 확인"), ("galaxy_connect", "갤럭시가 안 잡히면"), ("👥", "샵 선택 + 위에서 OS 선택"),
        ("phone_install", "설치+실행"), ("analytics", "📊 로그 PASS/FAIL"), ("todo_console", "뭐가 남았는지 확인")]),
    ("🤖 안드로이드 — Google Play Console 에 올릴 준비", [
        ("👥", "샵 선택 (3~5개)"), ("swap_check", "AAB 가 최신인지"), ("play_deploy", "콘솔·aab 열기 + 체크리스트"),
        ("👉", "직접: 콘솔에서 [검토를 위해 변경사항 제출]")]),
    ("🍎 iOS — App Store Connect 에 올릴 준비", [
        ("👥", "샵 선택 (3~5개)"), ("icon_alpha_check", "1024 아이콘 투명 픽셀 점검"), ("archive_upload", "Archive + 업로드 (확인창 한 번)"),
        ("⏳", "TestFlight 처리 10~30분 기다림"), ("ios_deploy", "App Store Connect 열기 + 체크리스트"),
        ("👉", "직접: 빌드 선택 후 [심사를 위해 제출]")]),
    ("🔍 어디까지 했는지만 확인한다", [
        ("open_excel", "배포_관리.xlsx"), ("todo_phone", "폰 설치 끝난 것/남은 것 (샵 선택)"), ("todo_console", "콘솔 확인 끝난 것/남은 것"),
        ("todo_loops", "엑셀 기준 남은 샵")]),
]


# ── 참고 자료 바로가기: key → (표시 이름, 경로, 무슨 파일인지)
REFS = {
    "xlsx": ("배포_관리.xlsx", SHEET_XLSX, "계획 시트 = 진행 관리용 입력 시트 (폰 테스트 O/보류 등)"),
    "list187": ("최종_전체187행.csv", LISTCSV, "GUI 샵 목록의 출처 — '최종 판정'이 '배포 가능'인 샵만 표시"),
    "shops": ("shops.csv", SHOPS_CSV, "make_shops_v2 가 읽는 샵 값 (앱 이름·패키지·Firebase·버전)"),
    "current": ("batches/current.csv", CURRENT, "지금 돌릴 배치. 이전 파일은 .bak_시각 으로 백업됨"),
    "hold": ("업로드_보류.csv", HOLD_CSV, "올리면 안 되는 샵 목록 (shop_id,reason,date). 여기 적으면 archive.sh 가 막고 GUI 가 ⏸ 로 경고해요"),
    "assets": ("assets/ 폴더", ASSETS, "샵별 icon.png·splash.png (asset_unzip 이 채움)"),
    "out": ("out/ 폴더", OUT, "만들어진 샵 프로젝트·AAB (out/new_<샵>/<샵>/)"),
    "logs": ("logs/ 폴더", LOGS, "phone·analytics·verify 실행 로그 (PASS/FAIL 근거)"),
    "uploads": ("ios_uploads.csv", LOGS / "ios_uploads.csv", "archive.sh UPLOAD=1 이 업로드에 성공할 때마다 남기는 기록 (샵·버전·빌드·시각)"),
    "scripts": ("scripts/ 폴더", SD, "스크립트 모음"),
    "config": ("config.env", C.config_path(), "경로·값 설정 파일 (GUI 의 ⚙ 설정으로도 고칠 수 있어요)"),
    "guide": ("사용법.md", ROOT / "docs" / "사용법.md", "처음 쓰는 사람을 위한 설명서"),
}

# 단계 페이지 맨 아래에 나오는 참고 자료
STEP_REFS = {
    "재료": ["list187", "shops", "assets", "config"],
    "만들기": ["current", "shops", "assets", "out", "scripts"],
    "검사": ["logs", "out", "current"],
    "폰 테스트": ["logs", "out", "xlsx"],
    "안드 배포": ["xlsx", "out", "guide"],
    "iOS 배포": ["xlsx", "uploads", "hold", "out", "guide"],
    "도구": ["scripts", "xlsx", "config"],
    CONSOLE_TAB: ["list187", "logs", "config"],
}

# 버튼 바로 아래에 붙는 참고 자료 (그 스크립트가 읽는 파일)
ACTION_REFS = {
    "asset_unzip": ["assets"], "csv_make": ["shops", "current"], "make_nobuild": ["shops", "current", "out"],
    "swap_build": ["assets", "out"], "swap_bump": ["current", "out"], "run_batch": ["current", "out"],
    "verify": ["logs"], "analytics": ["logs"], "phone_install": ["logs", "out"], "make_redo": ["shops", "current", "out"],
    "archive_upload": ["hold", "uploads"], "todo_loops": ["xlsx", "logs"],
}

# 결과 파일이 쌓이는 폴더를 바로 열어 주는 작업들 (이 복사본에는 해당 없음)
RESULT_DIRS = {}
RESULT_NOTE = {}
REF_SHORT = {"xlsx": "엑셀", "shops": "shops.csv", "current": "current.csv", "assets": "assets", "out": "out", "logs": "logs"}

# 쉬운 말 한 줄 요약으로 덮어쓰기
SHORT.update({k: v[0] for k, v in PLAIN.items() if v[0]})

SHORT.update({
    "console_android_status": "Play 콘솔 단계 조회 (읽기만)", "console_ios_status": "App Store Connect 단계 조회 (읽기만)",
    "console_store_verify_asc": "올리려던 버전이 심사 완료인지", "console_ios_prep": "새 버전·빌드 선택·수출 규정",
    "console_ios_age": "연령 등급 질문 입력", "console_ios_age_ads": "연령 등급 광고 질문만 예",
    "console_ios_china": "중국 본토 질문 2개", "console_ios_category": "기본 카테고리",
    "console_ios_privacy_price": "앱 개인정보·가격·국가", "console_ios_new_info": "설명·키워드·URL·저작권",
    "console_ios_review_info": "심사 연락처 복사 (첫 샵이 기준)", "console_play_prep": "새 버전 만들고 aab 올리기",
    "console_play_setup": "신규 앱 선언·스토어 등록정보", "console_play_countries": "프로덕션 모든 국가 선택",
})


# ⭐ 정석 배포: 이미지(asset)가 새로 들어오는 샵을 처음부터 끝까지.
STANDARD = [
    ("🧱 새 소스 만들기 (이미지 없이도 미리 가능)", [
        ("make_redo", "옛 템플릿·아직 없는 샵만: 최신 템플릿으로 new_ 프로젝트 새로 만들기 (CSV 값 반영) — 이미 최신인지는 확인창이 알려줘요")]),
    ("🖼 asset 도착 → 이미지 교체 · 빌드 · 검증", [
        ("asset_unzip", "zip 풀고 이미지를 assets/<샵>/ 에 배치"),
        ("swap_build", "assets 이미지를 각 new_ 폴더에 넣고(교체) AAB 빌드"),
        ("verify", "⭐ 교체 뒤 검증: CSV 값·이미지·AAB 검사 (자주 씀)"),
        ("icon_alpha_check", "iOS 올릴 샵: 1024 아이콘 투명 픽셀 점검 (업로드 거부 예방) — 나오면 icon_alpha fix")]),
    ("📱 폰 테스트 (제일 자주 씀)", [
        ("galaxy_connect", "🤖 갤럭시: 무선 연결 (실패하면 진단 + 다음 버튼 추천 · IP 가 바뀌면 [IP 저장 + 연결])"),
        ("ios_profile", "🍎 iOS 는 먼저: 서명 프로필 만들기 (이미 있는 샵은 건너뜀 · 안 하면 설치 때 Push 권한 오류)"),
        ("phone_install", "폰에 설치 + 실행"),
        ("analytics", "앱 로그 PASS/FAIL")]),
    ("🤖 안드로이드 — Google Play Console", [
        ("play_deploy", "콘솔·aab 열기 + 출시노트 복사 + 체크리스트"),
        ("👉", "직접: [검토를 위해 변경사항 제출] → 통과 후 [변경사항 게시]")]),
    ("🍎 iOS — Xcode 빌드 → App Store Connect", [
        ("archive_upload", "Xcode Archive(빌드) + 업로드 (업로드 보류 샵은 자동으로 막음)"),
        ("⏳", "TestFlight 처리 10~30분 기다림"),
        ("ios_deploy", "App Store Connect 열기 + 체크리스트"),
        ("👉", "직접: 빌드 선택 → [심사에 추가] → [심사에 제출] → 승인 후 [이 버전 출시]")]),
    ("📝 마무리", [
        ("👉", "직접: 출시 확인 후 배포 시트에 기록")]),
]


def usage_counts(actions):
    """{액션키: 횟수} — 액션이 부르는 스크립트 이름(.sh/.py)이 기록에 나온 횟수. 별칭(gc·gip·gt)도 셈."""
    import re
    texts = []
    files = [*sorted((HERE / "logs").glob("gui_*.txt"))]
    for f in files:
        try:
            texts.append(f.read_text(errors="ignore"))
        except OSError:
            pass
    blob = "\n".join(texts)
    alias = {"galaxy_connect": r"(?:^|[;\s])gc(?:\s|$)", "galaxy_ip": r"(?:^|[;\s])gip(?:\s|$)", "galaxy_tcpip": r"(?:^|[;\s])gt(?:\s|$)"}
    out = {}
    for k, a in actions.items():
        try:
            steps = a.build({"shops": ["x"], "os": "android", "asset": "", "date": "", "arg": ""})
        except Exception:
            steps = []
        names = set()
        for st in steps:
            names.update(re.findall(r"([A-Za-z0-9_]+\.(?:sh|py))", " ".join(map(str, st.argv))))
        if k.startswith("galaxy_"):
            names = set()
        n = sum(blob.count(nm) for nm in names)
        if k in alias:
            n += len(re.findall(alias[k], blob, re.M))
        out[k] = n
    return out
