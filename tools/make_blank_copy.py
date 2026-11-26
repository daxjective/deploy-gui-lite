"""내 데이터로 시작할 빈 양식 copy/blank 를 만든다 (헤더만 있는 csv·엑셀 + 빈 폴더). 헤더는 샘플 파일에서 그대로 읽는다.
사용: python3 tools/make_blank_copy.py   (이미 있으면 덮어쓰지 않고 멈춘다. 다시 만들려면 copy/blank 를 지우고 실행)"""
import csv
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from _parts import xlsx  # noqa: E402

SAMPLE, BLANK = ROOT / "copy" / "sample", ROOT / "copy" / "blank"
CSVS = [("sheets/shops.csv", True), ("sheets/최종_전체187행.csv", True), ("sheets/업로드_보류.csv", True), ("batches/current.csv", False)]  # (경로, BOM 여부)
NOTE = {
    "template": "여기에 샵 앱의 원본 Flutter 프로젝트를 apptemplate 폴더로 둡니다. 도구는 읽기만 합니다 (docs/필요한_데이터.md 3절).",
    "assets": "샵마다 assets/<샵아이디>/icon.png, splash.png 를 둡니다.",
    "out": "샵 만들기가 여기에 new_<샵>/<샵>/ 프로젝트를 만듭니다. 비워 두세요.",
    "logs": "검사·폰 테스트 기록이 쌓이는 곳입니다. 비워 두세요.",
    "live_apps": "스토어에 이미 나가 있는 앱(ig_<샵>) 폴더를 두는 자리입니다 (선택). 비워 두면 대조는 건너뜁니다.",
}


def main():
    if BLANK.exists():
        sys.exit(f"{BLANK} 가 이미 있어요. 다시 만들려면 지우고 실행하세요.")
    for rel, bom in CSVS:
        with open(SAMPLE / rel, encoding="utf-8-sig", newline="") as f:
            header = next(csv.reader(f))
        p = BLANK / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        with open(p, "w", encoding="utf-8-sig" if bom else "utf-8", newline="") as f:
            csv.writer(f).writerow(header)
    plan_header = xlsx.read_xlsx(SAMPLE / "sheets/배포_관리.xlsx")["계획"][0]
    xlsx.write_xlsx(BLANK / "sheets/배포_관리.xlsx", {"요약": [["배포 관리 요약"], ["입력은 '계획' 시트만 합니다."]], "계획": [plan_header]})
    for d, note in NOTE.items():
        (BLANK / d).mkdir(parents=True, exist_ok=True)
        (BLANK / d / "README.txt").write_text(note + "\n", encoding="utf-8")
    print("만들었어요:", BLANK)


if __name__ == "__main__":
    main()
