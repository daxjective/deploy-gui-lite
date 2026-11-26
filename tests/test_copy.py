"""정리한 복사본(copy/) 시험: 스크립트 문법, 경로 설정 우선순위, 샘플 모드 실행, GUI 정의 일관성, 회사 흔적 없음.
창은 띄우지 않는다 (GUI 는 정의와 import 까지만 본다). macOS 전용 도구(PlistBuddy·md5·sips)가 필요한 검사는 다른 OS 에서 건너뛴다."""
import os
import re
import subprocess
import sys
import tempfile
import shutil
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
COPY = ROOT / "copy"
MAC = sys.platform == "darwin"


def sh(*args, env=None, cwd=None):
    e = dict(os.environ)
    e.update(env or {})
    return subprocess.run(list(args), capture_output=True, text=True, env=e, cwd=cwd)


class Syntax(unittest.TestCase):
    def test_bash_syntax(self):
        for f in sorted((COPY / "scripts").glob("*.sh")):
            r = sh("bash", "-n", str(f))
            self.assertEqual(r.returncode, 0, f"{f.name}: {r.stderr}")

    def test_python_compiles(self):
        for f in list((COPY / "gui").glob("*.py")) + list((COPY / "scripts").glob("*.py")):
            r = sh(sys.executable, "-m", "py_compile", str(f))
            self.assertEqual(r.returncode, 0, f"{f.name}: {r.stderr}")


class ConfigPriority(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="cfg_"))
        (self.tmp / "config.env").write_text("DATA_DIR=./work\nOUT_DIR=./other_out\nPKG_PREFIX=com.fromfile\n", encoding="utf-8")

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _bash(self, extra_env=None):
        cmd = f'. "{COPY}/scripts/_config.sh"; echo "$DATA_DIR|$OUT_DIR|$LOG_DIR|$PKG_PREFIX"'
        r = sh("bash", "-c", cmd, env={"DEPLOY_CONFIG": str(self.tmp / "config.env"), **(extra_env or {})})
        self.assertEqual(r.returncode, 0, r.stderr)
        return r.stdout.strip().split("|")

    def test_file_values_and_defaults(self):
        data, out, log, pkg = self._bash({"OUT_DIR": "", "PKG_PREFIX": ""} if False else None)
        self.assertEqual(data, str((self.tmp / "work")))
        self.assertTrue(out.endswith("other_out"))           # 파일에 적은 값
        self.assertEqual(log, str(self.tmp / "work" / "logs"))   # 안 적으면 DATA_DIR 아래 기본값
        self.assertEqual(pkg, "com.fromfile")

    def test_env_wins(self):
        _, out, _, pkg = self._bash({"OUT_DIR": "/tmp/env_out", "PKG_PREFIX": "com.fromenv"})
        self.assertEqual(out, "/tmp/env_out")
        self.assertEqual(pkg, "com.fromenv")

    def test_missing_data_dir_fails(self):
        (self.tmp / "config.env").write_text("PKG_PREFIX=x\n", encoding="utf-8")
        r = sh("bash", "-c", f'. "{COPY}/scripts/_config.sh"', env={"DEPLOY_CONFIG": str(self.tmp / "config.env"), "DATA_DIR": ""})
        self.assertNotEqual(r.returncode, 0)

    def test_python_side_matches(self):
        code = ("import sys; sys.path.insert(0, %r); import config as C; v = C.load(); print(v['DATA_DIR'], v['OUT_DIR'], v['LOG_DIR'], v['PKG_PREFIX'])" % str(COPY / "gui"))
        r = sh(sys.executable, "-c", code, env={"DEPLOY_CONFIG": str(self.tmp / "config.env"), "DATA_DIR": "", "OUT_DIR": "", "LOG_DIR": "", "PKG_PREFIX": ""})
        self.assertEqual(r.returncode, 0, r.stderr)
        data, out, log, pkg = r.stdout.split()
        self.assertEqual(data, str((self.tmp / "work").resolve()))
        self.assertTrue(out.endswith("other_out"))
        self.assertEqual(log, str((self.tmp / "work" / "logs").resolve()))
        self.assertEqual(pkg, "com.fromfile")

    def test_save_keeps_comments_and_backs_up(self):
        (self.tmp / "config.env").write_text("# 설명\nDATA_DIR=./work\n", encoding="utf-8")
        code = ("import sys; sys.path.insert(0, %r); import config as C; C.save({'DATA_DIR': './x', 'PKG_PREFIX': 'com.n'})" % str(COPY / "gui"))
        r = sh(sys.executable, "-c", code, env={"DEPLOY_CONFIG": str(self.tmp / "config.env")})
        self.assertEqual(r.returncode, 0, r.stderr)
        t = (self.tmp / "config.env").read_text(encoding="utf-8")
        self.assertIn("# 설명", t)
        self.assertIn("DATA_DIR=./x", t)
        self.assertIn("PKG_PREFIX=com.n", t)
        self.assertTrue((self.tmp / "config.env.bak").exists())


@unittest.skipUnless(MAC, "PlistBuddy·md5·sips 가 필요 (macOS)")
class SampleMode(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="copy_sample_"))
        r = sh(sys.executable, str(ROOT / "tools" / "make_sample_copy.py"), str(cls.tmp / "sample"))
        assert r.returncode == 0, r.stderr
        cls.env = {"DATA_DIR": str(cls.tmp / "sample"), "DEPLOY_CONFIG": str(COPY / "config.env")}

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_verify_shops_real_logic(self):
        r = sh("bash", str(COPY / "scripts/verify_shops.sh"), env=self.env)
        out = r.stdout
        self.assertIn("검사 요약: 12 개 중 PASS 11 / FAIL 1", out)
        self.assertIn("mintmarket04", out)
        self.assertRegex(out, r"mintmarket04.*\n.*\n\s+❌ FAIL 5개")
        self.assertNotIn("Parse error", out + r.stderr)
        self.assertNotIn("integer expression", out + r.stderr)

    def test_android_only_shop_skips_ios_checks(self):
        out = sh("bash", str(COPY / "scripts/verify_shops.sh"), "sunnyfarm03", env=self.env).stdout
        self.assertIn("iOS 없음: 검사 생략", out)
        self.assertIn("PASS", out)

    def test_swap_check_no_unbound(self):
        r = sh("bash", str(COPY / "scripts/swap_assets.sh"), "--check", "greenbasket01", env=self.env)
        self.assertNotIn("unbound variable", r.stdout + r.stderr)

    def test_todo_loops_reads_xlsx_without_openpyxl(self):
        r = sh("bash", str(COPY / "scripts/todo_loops.sh"), env=self.env)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("엑셀 `폰 테스트(안드)` 이 빈칸", r.stdout)

    def test_todo_check(self):
        r = sh("bash", str(COPY / "scripts/todo_check.sh"), "phone", "android", "20260101", "greenbasket01", "coralshop06", env=self.env)
        self.assertIn("완료 1: greenbasket01", r.stdout)
        self.assertIn("아직 1: coralshop06", r.stdout)


class GuiDefinitions(unittest.TestCase):
    def test_actions_consistent(self):
        code = r'''
import sys
sys.path.insert(0, "%s")
import actions as A
acts = A.get_actions()
keys = {a.key for a in acts}
bad = []
for title, steps in A.SCENARIOS + A.STANDARD:
    bad += [k for k, _ in steps if k not in keys and k not in ("👥", "👉", "⏳")]
bad += [k for v in A.ACTION_REFS.values() for k in v if k not in A.REFS] + [k for v in A.STEP_REFS.values() for k in v if k not in A.REFS]
bad += [a.key for a in acts if a.tab not in A.TABS]
for a in acts:
    a.build({"shops": ["demoshop01"], "os": "android", "asset": "", "date": "20260101", "arg": "1.1.1.1"})
print(len(acts), bad)
''' % (COPY / "gui")
        r = sh(sys.executable, "-c", code, env={"DEPLOY_CONFIG": str(COPY / "config.env")})
        self.assertEqual(r.returncode, 0, r.stderr)
        n, bad = r.stdout.strip().split(" ", 1)
        self.assertEqual(bad, "[]")
        self.assertGreaterEqual(int(n), 30)

    def test_excluded_features_gone(self):
        text = "".join(p.read_text(encoding="utf-8") for p in (COPY / "gui").glob("*.py"))
        for k in ("push_prep", "apple_login", "apple_service_id", "ios_review_login", "shop_info", "member_update", "push_sync"):   # 콘솔 팩의 기능(ios_status 등)은 선택 기능으로 들어옴
            self.assertNotIn(f'"{k}"', text, k)


class NoCompanyTraces(unittest.TestCase):
    TOKENS = ["weed" + "soft", "flex" + "g", "weedtuk" + "link", "app" + "factory", "gmail" + ".com", "ZXYQ" + "4HFX", "/Vol" + "umes/", "/Us" + "ers/", "사수" + "님"]

    def test_none(self):
        hits = []
        for p in COPY.rglob("*"):
            if not p.is_file() or p.suffix in (".png", ".xlsx", ".pyc", ".aab", ".bak") or "__pycache__" in p.parts or "logs" in p.relative_to(COPY).parts[:2] and p.parent.name == "logs" and p.parent.parent.name == "gui":
                continue
            if p.name == "state.json":
                continue
            t = p.read_text(encoding="utf-8", errors="ignore")
            for tok in self.TOKENS:
                if tok in t:
                    hits.append(f"{p.relative_to(COPY)}: {tok}")
        self.assertEqual(hits, [])


if __name__ == "__main__":
    unittest.main()
