import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# 공용 부품(tools/_parts)을 import 할 수 있게 tools/ 를 경로에 올린다
sys.path.insert(0, str(ROOT / "tools"))
