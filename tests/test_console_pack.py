"""콘솔 자동화 팩 시험: 문법, 모의 실행 출력 형식, 판정 엔진 해석, 실제 모드 안전장치, GUI 탭 노출, 회사 흔적 없음.
실제 크롬은 절대 조작하지 않는다 (실제 모드는 안전장치가 멈추는 것까지만 본다)."""
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COPY = ROOT / "copy"
PACK = COPY / "console_pack"
FEATURES = "android_status ios_status store_verify_asc store_verify_ios ios_prep ios_age ios_age_ads ios_china ios_category ios_privacy_price ios_new_info ios_review_info play_prep play_setup play_countries".split()


def run(*args, env=None):
    e = dict(os.environ)
    e["DEPLOY_CONFIG"] = str(COPY / "config.env")
    e.pop("CONSOLE_MOCK", None)
    e.update(env or {})
    return subprocess.run(list(args), capture_output=True, text=True, env=e)


class Syntax(unittest.TestCase):
    def test_bash(self):
        files = [PACK / "console.sh", PACK / "_pack_env.sh"] + sorted((PACK / "real").glob("*.sh"))
        self.assertGreaterEqual(len(files), 16)
        for f in files:
            r = run("bash", "-n", str(f))
            self.assertEqual(r.returncode, 0, f"{f.name}: {r.stderr}")

    def test_python(self):
        for f in [PACK / "mock" / "mock_console.py", PACK / "real" / "store_verify_ios.py"]:
            r = run(sys.executable, "-m", "py_compile", str(f))
            self.assertEqual(r.returncode, 0, f"{f.name}: {r.stderr}")

    def test_every_feature_has_real_script(self):
        for f in FEATURES:
            ext = "py" if f == "store_verify_ios" else "sh"
            self.assertTrue((PACK / "real" / f"{f}.{ext}").is_file(), f)

    def test_real_scripts_use_settings_not_fixed_paths(self):
        for f in (PACK / "real").glob("*.sh"):
            if f.name == "chrome_window.sh":
                continue
            t = f.read_text(encoding="utf-8")
            self.assertIn("_pack_env.sh", t, f.name)
            self.assertNotIn("task#4", t, f.name)


class MockRun(unittest.TestCase):
    def test_list(self):
        r = run("bash", str(PACK / "console.sh"), "list")
        self.assertEqual(r.returncode, 0, r.stderr)
        for f in FEATURES:
            self.assertIn(f, r.stdout)

    def test_mock_default_and_format(self):
        r = run("bash", str(PACK / "console.sh"), "ios_category", "greenbasket01", "sunnyfarm03", "nope99")
        self.assertEqual(r.returncode, 0, r.stderr)
        out = r.stdout
        self.assertIn("모의 실행", out)
        self.assertIn("✅ 기본 카테고리 저장 확인", out)
        self.assertIn("⚠ iOS 스토어 ID 가 비어 있음", out)      # 안드만 샵은 iOS 기능에서 건너뜀
        self.assertIn("❌ CSV 에서 못 찾음", out)
        self.assertIn("요약", out)

    def test_every_feature_runs_in_mock(self):
        args = {
            "ios_privacy_price": ["greenbasket01=https://www.example.com"],
            "ios_new_info": ["greenbasket01=https://www.example.com"],
            "ios_review_info": ["greenbasket01", "blueharbor02"],
            "play_setup": ["greenbasket01", "https://www.example.com", "demo@example.com", "+820000000000"],
            "store_verify_ios": [],
        }
        for f in FEATURES:
            r = run("bash", str(PACK / "console.sh"), f, *args.get(f, ["greenbasket01"]))
            self.assertEqual(r.returncode, 0, f"{f}: {r.stdout}{r.stderr}")

    def test_override_result(self):
        r = run("bash", str(PACK / "console.sh"), "ios_age", "greenbasket01", env={"CONSOLE_MOCK_RESULTS": "greenbasket01:ios_age=fail"})
        self.assertIn("❌", r.stdout)

    def test_missing_domain_warns(self):
        r = run("bash", str(PACK / "console.sh"), "ios_new_info", "greenbasket01=")
        self.assertIn("⚠ 대표 도메인을 안 줘서", r.stdout)

    def test_mock_writes_nothing(self):
        with tempfile.TemporaryDirectory() as td:
            before = {p for p in Path(td).rglob("*")}
            run("bash", str(PACK / "console.sh"), "android_status", env={"LOG_DIR": td})
            self.assertEqual({p for p in Path(td).rglob("*")}, before)

    def test_status_tables(self):
        r = run("bash", str(PACK / "console.sh"), "android_status")
        self.assertIn("greenbasket01", r.stdout)
        self.assertNotIn("lilacmall07", r.stdout)     # 보류 샵은 조회 대상이 아님


class EngineReadsNewOutput(unittest.TestCase):
    def test_engine(self):
        code = r'''
import sys
sys.path.insert(0, "%s")
import engine
shops = ["greenbasket01", "sunnyfarm03", "nope99"]
a = engine.Analyzer(shops)
for line in sys.stdin:
    a.feed(line)
print({s: r["status"] for s, r in a.res.items()})
''' % (COPY / "gui")
        out = run("bash", str(PACK / "console.sh"), "ios_category", "greenbasket01", "sunnyfarm03", "nope99").stdout
        r = subprocess.run([sys.executable, "-c", code], input=out, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("'greenbasket01': 'ok'", r.stdout)
        self.assertIn("'sunnyfarm03': 'warn'", r.stdout)
        self.assertIn("'nope99': 'fail'", r.stdout)


class RealModeGuard(unittest.TestCase):
    """실제 모드가 '내 답이 맞다' 확인(CONSOLE_ACK=1) 없이는 아무것도 하지 않고 멈추는지만 본다. 크롬은 건드리지 않는다."""

    @unittest.skipUnless(sys.platform == "darwin", "실제 모드 안전장치는 macOS 에서만 의미가 있음")
    def test_blocks_without_ack(self):
        with tempfile.TemporaryDirectory() as td:
            r = run("bash", str(PACK / "console.sh"), "ios_age", "greenbasket01", env={"CONSOLE_MOCK": "0", "LOG_DIR": td, "CONSOLE_REPORT_DIR": td + "/rep"})
            self.assertEqual(r.returncode, 3, r.stdout + r.stderr)
            self.assertIn("스크립트 안에 들어 있습니다", r.stdout)
            self.assertIn("CONSOLE_ACK=1", r.stdout)

    def test_unknown_feature(self):
        r = run("bash", str(PACK / "console.sh"), "no_such_feature")
        self.assertEqual(r.returncode, 2)


class GuiTab(unittest.TestCase):
    def _probe(self, on):
        code = r'''
import sys
sys.path.insert(0, "%s")
import actions as A
acts = A.get_actions()
con = [a for a in acts if a.tab == A.CONSOLE_TAB]
keys = {a.key for a in acts}
bad = [a.key for a in acts if a.tab not in A.TABS]
for a in acts:
    a.build({"shops": ["greenbasket01", "blueharbor02"], "os": "android", "asset": "", "date": "20260101", "arg": "greenbasket01=https://www.example.com"})
print(len(con), A.CONSOLE_TAB in A.TABS, A.CONSOLE_TAB in A.STEPS, bad)
''' % (COPY / "gui")
        env = {"DEPLOY_CONFIG": str(COPY / "config.env")}
        if on:
            env["CONSOLE_PACK"] = "1"
        else:
            env["CONSOLE_PACK"] = "0"
        r = run(sys.executable, "-c", code, env=env)
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip()

    def test_hidden_by_default(self):
        self.assertEqual(self._probe(False), "0 False False []")

    def test_shown_when_on(self):
        self.assertEqual(self._probe(True), "14 True True []")


class NoRealNames(unittest.TestCase):
    TOKENS = ["weed" + "soft", "flex" + "g", "mo" + "all", "weedtuk" + "link", "gmail" + ".com", "/Vol" + "umes/", "/Us" + "ers/", "WEED" + "SOFT", "사수" + "님", "석" + "호"]

    def test_none(self):
        hits = []
        for p in PACK.rglob("*"):
            if not p.is_file() or "__pycache__" in p.parts:
                continue
            t = p.read_text(encoding="utf-8", errors="ignore")
            for tok in self.TOKENS:
                if tok in t:
                    hits.append(f"{p.relative_to(PACK)}: {tok}")
        self.assertEqual(hits, [])


if __name__ == "__main__":
    unittest.main()
