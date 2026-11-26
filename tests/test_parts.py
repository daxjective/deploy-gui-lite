"""공용 부품(tools/_parts: 버전 계산, PNG 검사, 엑셀 읽기·쓰기) 시험"""
import tempfile
import unittest
from pathlib import Path

from tests import helpers  # noqa: F401
from _parts import pngcheck, versions, xlsx


class VersionTest(unittest.TestCase):
    def test_android(self):
        self.assertEqual(versions.exp_android("10.0+100"), "10.1+101")
        self.assertEqual(versions.exp_android("9.9+99"), "10.0+100")
        self.assertEqual(versions.exp_android("10.9+109"), "11.0+110")

    def test_ios(self):
        self.assertEqual(versions.exp_ios("10.0+10.0"), "10.1+10.1")   # 빌드번호=이름 형태는 정상형
        self.assertEqual(versions.exp_ios("10.1+101"), "10.2+102")
        self.assertEqual(versions.exp_ios("10.1"), "10.2+10.2")

    def test_blank_and_broken(self):
        self.assertIsNone(versions.exp_ios(""))
        self.assertIsNone(versions.exp_android("10.x+abc"))
        self.assertFalse(versions.is_valid("10.x+abc"))

    def test_pubspec(self):
        self.assertEqual(versions.pubspec_form("10.2+102"), "10.2.0+102")


class PngTest(unittest.TestCase):
    def test_alpha(self):
        d = Path(tempfile.mkdtemp())
        pngcheck.write(d / "a.png", 64, 64, (1, 2, 3), hole=10)
        pngcheck.write(d / "b.png", 64, 64, (1, 2, 3))
        a, b = pngcheck.info(d / "a.png"), pngcheck.info(d / "b.png")
        self.assertEqual(a["transparent_pixels"], 100)
        self.assertEqual(b["transparent_pixels"], 0)
        self.assertEqual((a["width"], a["height"]), (64, 64))


class XlsxTest(unittest.TestCase):
    def test_roundtrip(self):
        d = Path(tempfile.mkdtemp())
        xlsx.write_xlsx(d / "x.xlsx", {"가": [["a", "b"], ["1", "특수 & <문자>"]]})
        self.assertEqual(xlsx.read_xlsx(d / "x.xlsx")["가"][1], ["1", "특수 & <문자>"])


if __name__ == "__main__":
    unittest.main()
