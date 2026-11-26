#!/bin/bash
# Play 오류 → minSdk 24 로 올리고 AAB 다시 만들기 (이미 만들어 둔 샵용)
# 쓰는 법: bash minsdk24.sh 샵1 샵2 ...
# 원본 템플릿은 이미 24 → 새로 만드는 샵은 자동으로 24
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
for S in "$@"; do
  P="$OUT_DIR/new_$S/$S"; G="$P/android/app/build.gradle"
  [ -f "$G" ] || { echo "❌ $S: 프로젝트 없음 ($P)"; continue; }
  sed -i '' -E 's/^( *minSdk *= *)2[0-3]( .*)?$/\124\2/' "$G"
  echo "== $S: $(grep -m1 -oE 'minSdk *= *[0-9]+' "$G")"
  ( cd "$P" && flutter build appbundle --release 2>&1 | tail -2 )
  bash "$SCRIPTS_DIR/verify_shops.sh" "$S" 2>&1 | grep -E "minSdk|PASS|FAIL" | tail -3
done
