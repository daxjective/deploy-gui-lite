"""GUI 안의 작은 논리(추천 명령의 OS 인자, 선택 수 표시)를 숨긴 창으로 시험한다.
복사본 폴더를 임시 위치에 통째로 복사해서 쓰므로 저장소의 상태 파일이나 샘플은 바뀌지 않는다.
화면을 못 띄우는 환경(서버 등)에서는 건너뛴다."""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import tests.helpers  # noqa: F401  (경로 설정)
from tests.helpers import ROOT

COPY = ROOT / "copy"

SCRIPT = r'''
import json, sys, tkinter as tk
sys.path.insert(0, "gui")
try:
    root = tk.Tk()
except Exception as e:
    print(json.dumps({"skip": str(e)})); sys.exit(0)
root.withdraw()
import deploy_gui as G
app = G.App(root)
out = {}
shops = [sid for sid, _ in app.shops]
only = sorted(app.android_only)
out["only"] = only
rec = [("폰에 설치", "phone_install", shops[:2])]
# 1) OS 미선택: Android / iOS 각각 한 줄, 빈 인자 없음
app.os_var.set("")
ex = app._expand_os(rec)
out["unselected"] = [(w, o, app._preview(k, s, o)) for w, k, s, o in ex]
out["preview_no_os"] = app._preview("phone_install", shops[:2])
# 2) 안드만 샵만 대상이면 Android 만
if only:
    ex2 = app._expand_os([("폰에 설치", "phone_install", [only[0]])])
    out["only_android"] = [o for _, _, _, o in ex2]
# 2-1) 안드만 샵이 섞인 대상: iOS 추천에서는 안드만 샵이 빠진다
if only:
    mix = [only[0]] + [x for x in shops if x not in only][:2]
    ex2b = app._expand_os([("폰에 설치  (" + ", ".join(mix) + ")", "phone_install", mix)])
    out["mixed"] = [(o, list(sh)) for _, _, sh, o in ex2b]
    out["mixed_why"] = [(o, w) for w, _, _, o in ex2b]
    out["mixed_only"] = only[0]
# 3) OS 선택됨: 그 값을 그대로
app.os_var.set("ios")
ex3 = app._expand_os(rec)
out["selected"] = [(o, app._preview(k, s, o)) for _, k, s, o in ex3]
# 4) OS 가 필요 없는 추천은 그대로
out["no_os_action"] = [o for _, _, _, o in app._expand_os([("검사", "verify", shops[:1])])]
# 5) 선택 수 표시
app.sel = shops[:3]
app._render_sel()
kids = app.tree.get_children()
app.tree.selection_set(kids[:2])
app._pick_count()
out["lbl_pick"] = app.lbl_pick.cget("text")
out["lbl_sel"] = app.lbl_sel.cget("text")
root.destroy()
print(json.dumps(out, ensure_ascii=False))
'''


class GuiLogic(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="gui_logic_"))
        cls.work = cls.tmp / "copy"
        shutil.copytree(COPY, cls.work, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", "*.log"))
        env = dict(os.environ, DEPLOY_CONFIG=str(cls.work / "config.env"))
        env.pop("DATA_DIR", None)
        r = subprocess.run([sys.executable, "-c", SCRIPT], cwd=cls.work, env=env, capture_output=True, text=True, timeout=120)
        line = [x for x in r.stdout.splitlines() if x.startswith("{")]
        if not line:
            raise unittest.SkipTest("화면을 띄울 수 없어 건너뜀: " + (r.stderr[-300:] or r.stdout[-300:]))
        cls.out = json.loads(line[-1])
        if "skip" in cls.out:
            raise unittest.SkipTest("화면을 띄울 수 없어 건너뜀: " + cls.out["skip"])

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_unselected_os_shows_both_and_never_empty_arg(self):
        rows = self.out["unselected"]
        self.assertEqual([o for _, o, _ in rows], ["android", "ios"])
        for why, os_, cmd in rows:
            self.assertNotIn("''", cmd)
            self.assertIn(f"phone.sh {os_} ", cmd.replace('"', ""))
            self.assertIn(os_ == "android" and "Android" or "iOS", why)

    def test_preview_without_os_is_empty(self):
        self.assertEqual(self.out["preview_no_os"], "")

    def test_android_only_shop_gets_android_only(self):
        if "only_android" in self.out:
            self.assertEqual(self.out["only_android"], ["android"])

    def test_ios_recommendation_excludes_android_only_shops(self):
        if "mixed" in self.out:
            d = dict((o, sh) for o, sh in self.out["mixed"])
            self.assertIn(self.out["mixed_only"], d["android"])
            self.assertNotIn(self.out["mixed_only"], d["ios"])
            self.assertTrue(d["ios"])
            # 추천 문구의 샵 목록도 명령과 같아야 한다 (안드만 샵이 문구에만 남지 않게)
            why = dict(self.out["mixed_why"])
            self.assertNotIn(self.out["mixed_only"], why["ios"])
            self.assertIn(self.out["mixed_only"], why["android"])

    def test_selected_os_is_used_as_is(self):
        rows = self.out["selected"]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0][0], "ios")
        self.assertIn("phone.sh ios ", rows[0][1])

    def test_action_without_os_untouched(self):
        self.assertEqual(self.out["no_os_action"], [None])

    def test_selection_labels_agree(self):
        self.assertIn("작업 대상(선택 목록) 3개", self.out["lbl_pick"])
        self.assertIn("고른 샵 2개", self.out["lbl_pick"])
        self.assertIn("작업 대상 3개 선택", self.out["lbl_sel"])


if __name__ == "__main__":
    unittest.main()
