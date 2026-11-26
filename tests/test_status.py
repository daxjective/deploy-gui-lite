"""샵 목록 상태 열(copy/gui/status.py) 시험: 가장 최근 기록 선택, 안드만 샵 iOS 생략, 기록 없음, 깨진 파일 무시. 창은 띄우지 않는다."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "copy" / "gui"))
import status as ST  # noqa: E402


def put(d, name, text):
    p = Path(d) / name
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")


class Verify(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="st_"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_latest_file_wins_per_shop(self):
        put(self.tmp, "verify_20260101-090000.csv", "shop_id,결과,실패수,실패 항목\nshopa,FAIL,1,x\nshopb,PASS,0,\n")
        put(self.tmp, "verify_20260101-101000.csv", "shop_id,결과,실패수,실패 항목\nshopa,PASS,0,\n")
        r = ST.latest_verify(self.tmp)
        self.assertEqual(r["shopa"], "PASS")   # 더 최근 파일이 이긴다
        self.assertEqual(r["shopb"], "PASS")   # 최근 파일에 없는 샵은 이전 기록을 쓴다 (일부 샵만 돌린 검사)

    def test_empty_or_missing_dir(self):
        self.assertEqual(ST.latest_verify(self.tmp), {})
        self.assertEqual(ST.latest_verify(self.tmp / "없는폴더"), {})
        self.assertEqual(ST.latest_console(self.tmp / "없는폴더"), {})

    def test_broken_files_ignored(self):
        (self.tmp / "verify_20260102-100000.csv").write_bytes(b"\xff\xfe\x00broken\x80")
        put(self.tmp, "verify_20260101-100000.csv", "shop_id,결과,실패수,실패 항목\nshopa,PASS,0,\n")
        put(self.tmp, "verify_notatime.csv", "shop_id,결과\nshopa,FAIL\n")   # 이름 규칙에 안 맞는 파일은 무시
        self.assertEqual(ST.latest_verify(self.tmp), {"shopa": "PASS"})


class Console(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="st_"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_newest_by_filename_time(self):
        put(self.tmp, "analytics_shopa_ios_20260101-100800.txt", "# shopa ios FAIL app_open=0\n")
        put(self.tmp, "analytics_shopa_ios_20260101-102000.txt", "# shopa ios PASS app_open=1\n")
        self.assertEqual(ST.latest_console(self.tmp)[("shopa", "ios")], "PASS")

    def test_no_verdict_line_is_check(self):
        put(self.tmp, "analytics_shopa_android_20260101-100000.txt", "I/flutter: app_open\n(중간에 멈춤)\n")
        self.assertEqual(ST.latest_console(self.tmp)[("shopa", "android")], "?")

    def test_last_verdict_line_in_file_wins(self):
        put(self.tmp, "analytics_shopa_android_20260101-100000.txt", "# shopa android FAIL\n...\n# shopa android PASS\n")
        self.assertEqual(ST.latest_console(self.tmp)[("shopa", "android")], "PASS")

    def test_other_shop_or_os_verdict_not_mixed(self):
        put(self.tmp, "analytics_shopa_android_20260101-100000.txt", "# shopb android PASS\n# shopa ios PASS\n")
        self.assertEqual(ST.latest_console(self.tmp)[("shopa", "android")], "?")

    def test_shop_id_with_underscore(self):
        put(self.tmp, "analytics_my_shop_android_20260101-100000.txt", "# my_shop android PASS\n")
        self.assertEqual(ST.latest_console(self.tmp)[("my_shop", "android")], "PASS")


class Build(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="st_"))

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_columns_and_android_only_skip(self):
        put(self.tmp, "verify_20260101-100000.csv", "shop_id,결과,실패수,실패 항목\nshopa,PASS,0,\nshopb,FAIL,3,x\nshopc,PASS,0,\n")
        put(self.tmp, "analytics_shopa_android_20260101-100000.txt", "# shopa android PASS\n")
        put(self.tmp, "analytics_shopa_ios_20260101-100000.txt", "# shopa ios FAIL\n")
        put(self.tmp, "analytics_shopc_android_20260101-100000.txt", "no verdict\n")
        r = ST.build(self.tmp, ["shopa", "shopb", "shopc", "shopd"], only_android={"shopc"})
        self.assertEqual(r["shopa"], (ST.OK, ST.OK, ST.FAIL))
        self.assertEqual(r["shopb"], (ST.FAIL, ST.NONE, ST.NONE))        # 기록 없음 "-"
        self.assertEqual(r["shopc"], (ST.OK, ST.CHECK, ST.SKIP))          # 안드만 샵의 iOS 는 "생략"
        self.assertEqual(r["shopd"], (ST.NONE, ST.NONE, ST.NONE))

    def test_android_only_from_list_and_current_csv(self):
        put(self.tmp, "list.csv", "shop_id,최종 판정\nshopa,배포 가능(안드만)\nshopb,배포 가능\n")
        put(self.tmp, "cur.csv", "shop_id,ios_store_id,android_version,ios_version\nshopc,,10.0+100,\nshopd,id1,10.0+100,10.0+10.0\nshope,id2,10.0+100,\n")
        r = ST.android_only(self.tmp / "list.csv", self.tmp / "cur.csv")
        self.assertEqual(r, {"shopa", "shopc"})       # shope 는 iOS 버전만 비었으므로 안드만이 아님 (스토어 ID 가 있음)
        self.assertEqual(ST.android_only(self.tmp / "없음.csv", self.tmp / "없음2.csv"), set())

    def test_sort_order_puts_failures_first(self):
        order = sorted([ST.OK, ST.NONE, ST.FAIL, ST.SKIP, ST.CHECK], key=lambda m: ST.SORT_ORDER[m])
        self.assertEqual(order, [ST.FAIL, ST.CHECK, ST.NONE, ST.SKIP, ST.OK])


class WithSample(unittest.TestCase):
    """샘플 생성기가 만든 기록으로 모든 경우(통과·실패·직접 확인·기록 없음·생략)가 한 번씩 나오는지"""

    @classmethod
    def setUpClass(cls):
        cls.tmp = Path(tempfile.mkdtemp(prefix="st_sample_"))
        r = subprocess.run([sys.executable, str(ROOT / "tools" / "make_sample_copy.py"), str(cls.tmp / "sample")], capture_output=True, text=True)
        assert r.returncode == 0, r.stderr

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmp, ignore_errors=True)

    def test_sample_shows_every_case(self):
        S = self.tmp / "sample"
        ids = ["greenbasket01", "blueharbor02", "sunnyfarm03", "mintmarket04", "amberdeli05", "coralshop06", "peachgarden08"]
        r = ST.build(S / "logs", ids, ST.android_only(S / "sheets/최종_전체187행.csv", S / "batches/current.csv"))
        self.assertEqual(r["greenbasket01"], (ST.OK, ST.OK, ST.OK))      # 예전 실패보다 나중 통과가 이김
        self.assertEqual(r["blueharbor02"], (ST.OK, ST.OK, ST.FAIL))
        self.assertEqual(r["sunnyfarm03"], (ST.OK, ST.OK, ST.SKIP))
        self.assertEqual(r["mintmarket04"], (ST.FAIL, ST.NONE, ST.NONE))
        self.assertEqual(r["amberdeli05"], (ST.OK, ST.CHECK, ST.NONE))
        self.assertEqual(r["coralshop06"], (ST.NONE, ST.NONE, ST.NONE))
        self.assertEqual(r["peachgarden08"][0], ST.FAIL)


if __name__ == "__main__":
    unittest.main()
