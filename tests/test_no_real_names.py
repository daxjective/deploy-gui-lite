"""샘플·문서·코드에 실제 회사·샵·계정 흔적이 없는지 검사 (포트폴리오·타인 공유용 안전망)."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# 문자열을 쪼개 적어 이 파일 자신이 걸리지 않게 한다
BANNED = ["weed" + "soft", "flex" + "g", "위드" + "소프트", "ZXYQ" + "4HFX76", "Hyung" + "Jun", "tasty" + "pack", "gmlwo" + "0920", "purethink" + "12", "wguna" + "2025", "daxjective" + "@", "gmail" + ".com", "weedtuk" + "link", "app" + "factory", "click" + "748", "begin" + "us1", "ZXYQ" + "4HFX", "/Vol" + "umes/", "/Us" + "ers/"]


class NoRealNames(unittest.TestCase):
    def test_none(self):
        hits = []
        for p in ROOT.rglob("*"):
            if not p.is_file() or ".git" in p.parts or "__pycache__" in p.parts or "_참고_원본_md" in p.parts or p.suffix in (".png", ".xlsx", ".pyc", ".bak") or p.name in ("config.json", "state.json") or "logs" in p.relative_to(ROOT).parts:
                continue
            t = p.read_text(encoding="utf-8", errors="ignore")
            for b in BANNED:
                if b in t:
                    hits.append(f"{p.relative_to(ROOT)}: {b}")
        self.assertEqual(hits, [])


if __name__ == "__main__":
    unittest.main()
