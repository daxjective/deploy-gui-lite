#!/usr/bin/env bash
#
# swap_assets.sh — 샵별 아이콘 / 인앱 스플래시 이미지 교체
#
# 입력 (shop_assets/<샵아이디>/ 안):
#   icon.png    → 있으면 앱 아이콘 교체 + `dart run flutter_launcher_icons` 재생성
#   splash.png  → 있으면 인앱 스플래시 이미지 교체 (assets/splash/splash.png, 재생성 명령 불필요)
#   * 둘 중 하나만 있어도 됨. 없는 건 안 건드림.
#   * 네이티브 스플래시(transparent.png)는 대상 아님.
#
# 사용법:
#   bash swap_assets.sh                     # shop_assets/ 안 모든 샵 폴더
#   bash swap_assets.sh demoshop01 demoshop02   # 지정 샵만
#   bash swap_assets.sh --dry-run demoshop01  # 파일 복사만 (재생성/빌드 안 함)
#   bash swap_assets.sh --build   demoshop01  # 교체+재생성 후 릴리즈 빌드 (버전 그대로)
#   bash swap_assets.sh --bump    demoshop01  # 교체+재생성+빌드 + 버전 +0.1/+1 후 CSV 기록
#   bash swap_assets.sh --check   demoshop01  # 아무것도 안 바꿈: new 프로젝트 있나 · 이미지 이미 바뀌었나 · AAB 최신인가 → 다음 명령 출력
#   (끝나면 샵 이름이 들어간 '다음 명령'을 출력함)
#
set -uo pipefail

########################################
# 설정
########################################
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
ASSETS_SRC="${ASSETS_SRC:-$ASSETS_DIR}"
CSV="${CSV:-$CURRENT_CSV}"
WORK="${WORK:-$LOG_DIR}"
OUT_BASE="${OUT_BASE:-$OUT_DIR}"
KEYSTORE="${KEYSTORE:-$KEYSTORE_PATH}"

dest_dir_for() { echo "${OUT_BASE}/new_${1}/${1}"; }

export PATH="$PATH:$EXTRA_PATH"

########################################
# 인자
########################################
DRYRUN=0; DO_BUILD=0; BUMP=0; CHECK=0
FILTER=()
for a in "$@"; do
  case "$a" in
    --dry-run) DRYRUN=1 ;;
    --build)   DO_BUILD=1 ;;
    --bump)    DO_BUILD=1; BUMP=1 ;;
    --check)   CHECK=1 ;;
    --*)       echo "알 수 없는 옵션: $a"; exit 2 ;;
    *)         FILTER+=("$a") ;;
  esac
done

LOGDIR="$WORK/logs"
REPORT="$WORK/assets_report.csv"
WRITEBACK="$WORK/.assets_version_writeback"
mkdir -p "$LOGDIR"
[ -f "$REPORT" ] || echo "shop_id,changed,status,version,finished_at,log" > "$REPORT"

in_filter() {
  [ ${#FILTER[@]} -eq 0 ] && return 0
  local x; for x in "${FILTER[@]}"; do [ "$x" = "$1" ] && return 0; done
  return 1
}
sed_i() { LC_ALL=C sed -i '' "$@"; }

# "10.0+100" -> "10.1+101"
next_version() {
  local cur="$1" n c
  n="${cur%%+*}"
  case "$cur" in *+*) c="${cur##*+}" ;; *) c="" ;; esac
  [ -z "$n" ] && n="0.0"
  n="$(echo "scale=1; $n + 0.1" | bc)"
  case "$n" in .*) n="0$n" ;; esac
  [ -n "$c" ] && c=$((c + 1))
  if [ -n "$c" ]; then echo "${n}+${c}"; else echo "$n"; fi
}
csv_version_of() { awk -F, -v s="$1" 'NR>1 && $1==s {print $7; exit}' "$CSV"; }

########################################
# 프리플라이트
########################################
[ -d "$ASSETS_SRC" ] || { echo "이미지 폴더 없음: $ASSETS_SRC"; exit 1; }
command -v flutter >/dev/null || { echo "flutter 없음 (PATH 확인)"; exit 1; }
command -v bc      >/dev/null || { echo "bc 없음"; exit 1; }
if [ "$DO_BUILD" = 1 ] && [ ! -f "$KEYSTORE" ]; then echo "keystore 없음: $KEYSTORE"; exit 1; fi

########################################
# 한 개 샵
########################################
process() {
  local id="$1"
  local proj log src_icon src_splash
  proj="$(dest_dir_for "$id")"
  log="$LOGDIR/assets_$id.log"
  src_icon="$ASSETS_SRC/$id/icon.png"
  src_splash="$ASSETS_SRC/$id/splash.png"

  if [ ! -d "$proj" ]; then
    echo "  ! $id : 프로젝트 없음 ($proj) — make_shops.sh 로 먼저 생성 필요"
    echo "$id,-,NO_PROJECT,-,$(date '+%F %T'),$log" >> "$REPORT"
    return 1
  fi
  if [ ! -f "$src_icon" ] && [ ! -f "$src_splash" ]; then
    echo "  = $id : icon.png/splash.png 둘 다 없음 — 건너뜀"
    return 0
  fi

  local changed=""
  [ -f "$src_icon" ]   && changed="icon"
  [ -f "$src_splash" ] && changed="${changed:+$changed+}splash"

  : > "$log"
  (
    set -e
    exec >>"$log" 2>&1
    echo "==== $id  $(date)   [$changed] ===="
    cd "$proj"

    if [ -f "$src_icon" ]; then
      mkdir -p assets/icon;   cp "$src_icon" assets/icon/icon.png;      echo "[icon] 파일 교체"
    fi
    if [ -f "$src_splash" ]; then
      mkdir -p assets/splash; cp "$src_splash" assets/splash/splash.png; echo "[splash] 파일 교체"
    fi

    if [ "$DRYRUN" = 1 ]; then echo "[dry-run] 복사만 하고 종료"; exit 0; fi

    # 아이콘 재생성이나 빌드가 필요하면 의존성부터
    if [ -f "$src_icon" ] || [ "$DO_BUILD" = 1 ]; then
      flutter pub get
    fi
    if [ -f "$src_icon" ]; then
      echo "[icon] dart run flutter_launcher_icons"
      dart run flutter_launcher_icons
    fi

    # 버전 증가 (--bump)
    if [ "$BUMP" = 1 ]; then
      base_v="$(csv_version_of "$id")"
      if [ -n "$base_v" ]; then
        nv="$(next_version "$base_v")"
        echo "[version] $base_v -> $nv"
        sed_i 's|versionName = "[^"]*"|versionName = "'"${nv%%+*}"'"|' android/app/build.gradle
        sed_i '/<key>CFBundleShortVersionString<\/key>/{n;s|<string>[^<]*</string>|<string>'"${nv%%+*}"'</string>|;}' ios/Runner/Info.plist
        case "$nv" in *+*)
          sed_i 's|versionCode = [0-9][0-9]*|versionCode = '"${nv##*+}"'|' android/app/build.gradle
          sed_i '/<key>CFBundleVersion<\/key>/{n;s|<string>[^<]*</string>|<string>'"${nv##*+}"'</string>|;}' ios/Runner/Info.plist
          sed_i 's|^version: .*|version: '"$nv"'|' pubspec.yaml
        ;; esac
        echo "$nv" > .assets_newver
      else
        echo "[version] CSV에 '$id' version 값 없음 — 증가 생략"
      fi
    fi

    if [ "$DO_BUILD" = 1 ]; then
      echo "[build] flutter build appbundle --release"
      flutter build appbundle --release
      ls -lh build/app/outputs/bundle/release/*.aab 2>/dev/null || true
      # 같은 이미지로 다시 돌리면 Gradle 이 '최신'이라며 건너뛰어 AAB 시각이 옛날로 남음 → verify_shops 가 '오래됨'으로 오판. 빌드가 성공했으니 시각을 갱신
      touch build/app/outputs/bundle/release/app-release.aab 2>/dev/null || true
    fi
    echo "[완료] $id  $(date)"
  )
  local rc=$?
  # process 가 if 안에서 불려 서브셸의 set -e 가 꺼져 있음 → cp/rm 실패(Operation not permitted 등)도 성공으로 보고되던 문제. 로그에 실패 흔적이 있으면 실패로 처리
  if [ $rc -eq 0 ] && grep -qE "Operation not permitted|: No such file or directory|Permission denied|FAILURE: Build failed|Gradle task .* failed" "$log" 2>/dev/null; then
    echo "  ! $id : 로그에 실패 흔적 있음 — 실패로 처리 (맨 위 줄 확인: $log)"; rc=1
  fi

  local newver=""
  if [ -f "$proj/.assets_newver" ]; then newver="$(cat "$proj/.assets_newver")"; rm -f "$proj/.assets_newver"; fi

  if [ $rc -eq 0 ]; then
    echo "$id,$changed,OK,${newver:--},$(date '+%F %T'),$log" >> "$REPORT"
    [ -n "$newver" ] && printf '%s\t%s\n' "$id" "$newver" >> "$WRITEBACK"
    echo "  > $id : OK ($changed)${newver:+  버전 $newver}"
  else
    echo "$id,$changed,FAIL,-,$(date '+%F %T'),$log" >> "$REPORT"
    echo "  > $id : 실패 (rc=$rc)  로그: $log"
  fi
  return $rc
}

########################################
# 대상 목록
########################################
targets=()
if [ ${#FILTER[@]} -gt 0 ]; then
  targets=("${FILTER[@]}")
else
  for d in "$ASSETS_SRC"/*/; do
    [ -d "$d" ] || continue
    targets+=("$(basename "$d")")
  done
fi
[ ${#targets[@]} -eq 0 ] && { echo "대상 없음 — $ASSETS_SRC 에 <샵아이디>/ 폴더를 넣어줘"; exit 0; }

SD="$(cd "$(dirname "$0")" && pwd)"
# --check: 파일을 바꾸지 않고 상태만 본다
if [ "$CHECK" = 1 ]; then
  TODO_SWAP=(); TODO_MAKE=(); TODO_PHONE=()
  for id in "${targets[@]}"; do
    in_filter "$id" || continue
    proj="$(dest_dir_for "$id")"
    if [ ! -d "$proj" ]; then echo "  ✗ $id : new 프로젝트 없음"; TODO_MAKE+=("$id"); continue; fi
    ic="$ASSETS_SRC/$id/icon.png"; sp="$ASSETS_SRC/$id/splash.png"; st=""
    [ -f "$ic" ] && st="$st icon=$(python3 "$SD/img_same.py" "$ic" "$proj/assets/icon/icon.png" 2>/dev/null || echo ?)"
    [ -f "$sp" ] && st="$st splash=$(python3 "$SD/img_same.py" "$sp" "$proj/assets/splash/splash.png" 2>/dev/null || echo ?)"
    aab="$proj/build/app/outputs/bundle/release/app-release.aab"
    if [ ! -f "$aab" ]; then ab="AAB 없음"; elif [ -f "$ic" ] && [ "$aab" -ot "$ic" ]; then ab="AAB가 이미지보다 오래됨"; else ab="AAB 최신"; fi
    case "$st $ab" in
      *X\(*|*"없음"*|*"오래됨"*) TODO_SWAP+=("$id")
        im="이미지 교체 ✅"; case "$st" in *X\(*) im="이미지 교체 ☐ (아직 옛 이미지)";; esac
        bd="AAB 빌드 ✅"; case "$ab" in *"없음"*) bd="AAB 빌드 ☐ (없음)";; *"오래됨"*) bd="AAB 빌드 ☐ (이미지보다 오래됨)";; esac
        echo "  ☐ $id : 이미지 폴더 ✅ / $im / $bd" ;;
      *) TODO_PHONE+=("$id") ;;
    esac
  done
  echo; echo "======== 요약 ========"
  echo "  ✅ 이미지 교체 + AAB 빌드까지 끝남: ${#TODO_PHONE[@]}곳  (다음 = 폰 테스트)"
  echo "  ☐ 교체/빌드 남음: ${#TODO_SWAP[@]}곳 ${TODO_SWAP[*]-}"
  [ ${#TODO_MAKE[@]} -gt 0 ] && echo "  ✗ new 프로젝트 없음: ${#TODO_MAKE[@]}곳"
  echo; echo "======== 다음 명령 ========"
  [ ${#TODO_MAKE[@]} -gt 0 ]  && echo "new 프로젝트 만들기(make_shops 먼저): ${TODO_MAKE[*]-}"
  [ ${#TODO_SWAP[@]} -gt 0 ]  && echo "이미지 교체+다시 빌드:  bash $SD/swap_assets.sh --build ${TODO_SWAP[*]-}"
  [ ${#TODO_PHONE[@]} -gt 0 ] && echo "이미 최신 → 폰 테스트:  bash $SD/phone.sh android ${TODO_PHONE[*]-}"
  exit 0
fi

rm -f "$WRITEBACK"
ok=0; fail=0; skip=0; OKIDS=(); FAILIDS=()
for id in "${targets[@]}"; do
  in_filter "$id" || continue
  if process "$id"; then ok=$((ok+1)); OKIDS+=("$id"); else fail=$((fail+1)); FAILIDS+=("$id"); fi
done

# 버전 CSV 반영 (빌드 성공 + --bump 인 샵만)
if [ -s "$WRITEBACK" ]; then
  BK="$CSV.bak.$(date +%Y%m%d-%H%M%S)"
  cp "$CSV" "$BK"
  awk -F, -v OFS=, '
    NR==FNR { split($0,a,"\t"); nv[a[1]]=a[2]; next }
    /^[[:space:]]*#/ || NF==0 { print; next }
    FNR==1 && $1=="shop_id" { if (NF<7) $0=$0 ",version"; print; next }
    { if ($1 in nv) { while (NF<7) $0=$0 ","; $7=nv[$1] } print }
  ' "$WRITEBACK" "$CSV" > "$CSV.tmp" && mv "$CSV.tmp" "$CSV"
  echo " CSV 버전 갱신: $(wc -l < "$WRITEBACK" | tr -d ' ') 개 샵  (백업: $BK)"
fi
rm -f "$WRITEBACK"

echo
echo "======== 요약 ========  성공 $ok / 실패 $fail"
echo " 리포트: $REPORT"
echo
echo "======== 다음 명령 ========"
[ ${#FAILIDS[@]} -gt 0 ] && echo "실패한 샵 로그 확인: ${FAILIDS[*]}  (new 프로젝트 없으면 make_shops 먼저)"
if [ ${#OKIDS[@]} -gt 0 ]; then
  [ "$DRYRUN" = 1 ] && echo "(dry-run 이라 빌드 안 됨) 빌드:  bash $SD/swap_assets.sh --build ${OKIDS[*]}"
  if [ "$DRYRUN" != 1 ]; then
    [ "$DO_BUILD" != 1 ] && echo "AAB 다시 빌드:  bash $SD/swap_assets.sh --build ${OKIDS[*]}"
    echo "확인:           bash $SD/swap_assets.sh --check ${OKIDS[*]}"
    echo "안드 폰 테스트: bash $SD/phone.sh android ${OKIDS[*]}"
    echo "iOS 서명 준비:  (샵마다) bash $SD/xcode.sh <샵>  → Signing & Capabilities 빨간 에러 없는지"
    echo "iOS 폰 테스트:  bash $SD/phone.sh ios ${OKIDS[*]}"
  fi
fi
[ $fail -eq 0 ]
