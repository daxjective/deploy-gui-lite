#!/usr/bin/env bash
# 내 작업용 실행기: $CURRENT_CSV 의 샵을 1단계(복사·치환·Firebase) → 2단계(이미지 교체·빌드) → 3단계(검사) 순서로 돌림
# 사용: bash scripts/run_batch.sh   (결과: out/new_<샵>, 로그: logs/run_<시각>.log)
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
LOG="$LOG_DIR/run_$(date +%Y%m%d-%H%M%S).log"
cd "$D"
echo "=== 1단계 make_shops_v2 --no-build $(date)" | tee -a "$LOG"
bash "$SCRIPTS_DIR/make_shops_v2.sh" --no-build 2>&1 | tee -a "$LOG"
echo "=== 2단계 swap_assets --build $(date)" | tee -a "$LOG"
bash "$SCRIPTS_DIR/swap_assets.sh" --build 2>&1 | tee -a "$LOG"
echo "=== 3단계 verify_shops (CSV 값이 파일에 제대로 들어갔는지) $(date)" | tee -a "$LOG"
bash "$SCRIPTS_DIR/verify_shops.sh" 2>&1 | tee -a "$LOG"
echo "=== 끝 $(date)" | tee -a "$LOG"
