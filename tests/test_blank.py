"""copy/blank (빈 양식) 의 헤더가 샘플과 같고, 비어 있어도 목록 스크립트가 돌아가는지 검사."""
import csv
import os
import subprocess
import unittest
from pathlib import Path

from tools._parts import xlsx

ROOT = Path(__file__).resolve().parent.parent
S, B = ROOT / "copy" / "sample", ROOT / "copy" / "blank"


def head(p):
    with open(p, encoding="utf-8-sig", newline="") as f:
        return list(csv.reader(f))


class Blank(unittest.TestCase):
    def test_csv_headers_match_sample_and_have_no_rows(self):
        for rel in ("sheets/shops.csv", "sheets/최종_전체187행.csv", "sheets/업로드_보류.csv", "batches/current.csv"):
            rows = head(B / rel)
            self.assertEqual(rows, [head(S / rel)[0]], rel)

    def test_xlsx_plan_header_only(self):
        plan = xlsx.read_xlsx(B / "sheets/배포_관리.xlsx")["계획"]
        self.assertEqual(plan, [xlsx.read_xlsx(S / "sheets/배포_관리.xlsx")["계획"][0]])

    def test_todo_loops_runs_on_blank(self):
        env = {**os.environ, "DEPLOY_CONFIG": "/dev/null", "DATA_DIR": str(B)}
        r = subprocess.run(["bash", str(ROOT / "copy/scripts/todo_loops.sh")], env=env, capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("해야 할 것 없음", r.stdout)


if __name__ == "__main__":
    unittest.main()
