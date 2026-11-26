"""목록의 iOS 칸 '생략' 판정과 iOS 추천(문구와 명령)의 안드만 샵 제외가 같은 기준인지 시험한다 (화면 없이 순수 함수로)."""
import unittest

import tests.helpers  # noqa: F401  (경로 설정)
from tests.helpers import ROOT
import sys

sys.path.insert(0, str(ROOT / "copy" / "gui"))
import status as ST  # noqa: E402


class IosSkipConsistency(unittest.TestCase):
    SHOPS = ["aa01", "bb02", "cc03", "dd04"]
    ONLY = {"bb02", "dd04"}

    def test_pick_for_ios_drops_android_only(self):
        self.assertEqual(ST.pick_for_os(self.SHOPS, "ios", self.ONLY), ["aa01", "cc03"])

    def test_pick_for_android_keeps_all(self):
        self.assertEqual(ST.pick_for_os(self.SHOPS, "android", self.ONLY), self.SHOPS)

    def test_list_column_skip_equals_missing_from_ios_recommendation(self):
        res = ST.build("/nonexistent_dir_for_test", self.SHOPS, self.ONLY)
        skipped = {s for s, (_, _, ios) in res.items() if ios == ST.SKIP}
        picked = set(ST.pick_for_os(self.SHOPS, "ios", self.ONLY))
        self.assertEqual(skipped, set(self.SHOPS) - picked)      # 생략인 샵 = 추천에서 빠진 샵
        self.assertTrue(picked)                                    # 생략이 아닌 샵은 추천에 있다

    def test_label_lists_the_same_shops_as_the_command(self):
        why = "폰에 설치  (" + ", ".join(self.SHOPS) + ")"
        pick = ST.pick_for_os(self.SHOPS, "ios", self.ONLY)
        out = ST.relabel_why(why, self.SHOPS, pick)
        self.assertEqual(out, "폰에 설치  (aa01, cc03)")
        for s in self.ONLY:
            self.assertNotIn(s, out)

    def test_label_untouched_when_pattern_absent_or_android(self):
        self.assertEqual(ST.relabel_why("다른 문구", self.SHOPS, ["aa01"]), "다른 문구")
        why = "폰에 설치  (" + ", ".join(self.SHOPS) + ")"
        self.assertEqual(ST.relabel_why(why, self.SHOPS, self.SHOPS), why)


if __name__ == "__main__":
    unittest.main()
