#!/usr/bin/env bash
#
# make_shops_v2.sh  (make_shops.sh 기반, 2026-10-07)
#   v2 변경점:
#   - CSV 헤더 이름으로 칸을 읽음. 새 칸: android_version, ios_version, ios_bundle_id
#       android_version = Play 최신 App Bundle  "버전이름+버전코드"   예) 10.0+101
#       ios_version     = App Store 최신 업로드 "버전+빌드"          예) 10.0+10.0  /  10.4+11
#       ios_bundle_id   = iOS 번들ID가 안드로이드 패키지와 다를 때만  예) com.example.demoshop01
#     (예전 version 칸만 있는 CSV도 그대로 동작: 안드/iOS 모두 version 값 사용)
#   - 안드로이드와 iOS를 각자 값으로 따로 올림
#       안드: 이름 +0.1 / 코드 +1   (이름이 10 미만 = 1.x 옛 버전이면 이름은 10.0)
#       iOS : 이름 +0.1 / 빌드가 버전과 같은 모양(10.0)이면 새 이름, 정수(11)면 +1
#   - 버전 모양이 이상하면(10.0.30480 등) 복사 전에 그 샵을 실패 처리 (잘못된 값으로 덮어쓰지 않음)
#   - pubspec version 을 x.y.0+code 로 씀, 중간 실패 시 FAIL 로 기록(원본은 실패해도 OK 로 기록됨)
#   - CSV 버전을 덮어쓰지 않음. 만든 값은 $WORK/built_versions.csv 에 기록
#
# (아래는 원본 설명)
# make_shops.sh
#   $TEMPLATE_NAME 원본 프로젝트를 샵별로 복제 -> 문자열/패키지 치환 -> Firebase 연결
#   -> 안드로이드 릴리즈(appbundle) 빌드 검증 까지 자동 처리.
#
# 사용법:
#   bash make_shops.sh                # shops.csv 의 모든 샵 처리 (이미 완료된 샵은 건너뜀)
#   bash make_shops.sh demoshop02 foo   # 지정한 샵만 처리 (파일럿용)
#   bash make_shops.sh --redo demoshop02   # 완료 표시 무시하고 다시 처리
#   bash make_shops.sh --dry-run demoshop02 # 복사+치환만. Firebase/빌드는 건너뜀 (생성물 눈으로 확인용)
#   bash make_shops.sh --no-build        # Firebase 연결까지만, 빌드 안 함
#   bash make_shops.sh --no-firebase     # 복사+치환만 (--dry-run 과 동일)
#
# 사전 준비 (이 스크립트가 대신 못 하는 1회 작업):
#   1) firebase CLI 에 계정 3개 로그인:  firebase login:add   (3번 반복)
#   2) 릴리즈 keystore 가 아래 KEYSTORE 경로에 있어야 함
#   3) shops.csv 채우기
#
set -uo pipefail

########################################
# 설정
########################################
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
SRC="${SRC:-$TEMPLATE_DIR}"          # 원본 (절대 수정 안 함)
CSV="${CSV:-$CURRENT_CSV}"
WORK="${WORK:-$LOG_DIR}"         # 로그/리포트 저장 위치
KEYSTORE="${KEYSTORE:-$KEYSTORE_PATH}"
OUT_BASE="${OUT_BASE:-$OUT_DIR}"                       # 샵 프로젝트 생성 최상위 경로

# 생성 위치:  $OUT_BASE/new_<샵아이디>/<샵아이디>/
dest_wrapper_for() { echo "${OUT_BASE}/new_${1}"; }
dest_dir_for()     { echo "${OUT_BASE}/new_${1}/${1}"; }

OLD_ID="$TEMPLATE_NAME"                 # 원본에서 바뀌어야 하는 토큰
OLD_PKG_PREFIX="$PKG_PREFIX"           # 원본 패키지 prefix ($PKG_PREFIX.<템플릿 이름>)

BUILD_CMD=(flutter build appbundle --release)   # 안드로이드 서명 릴리즈. .aab 산출
# APK 도 필요하면 아래 주석 해제
# BUILD_APK=1

export PATH="$PATH:$EXTRA_PATH"

########################################
# 인자 파싱
########################################
REDO=0; DRYRUN=0; DO_FIREBASE=1; DO_BUILD=1; NOBUMP=0
FILTER=()
for a in "$@"; do
  case "$a" in
    --redo)        REDO=1 ;;
    --dry-run)     DRYRUN=1; DO_FIREBASE=0; DO_BUILD=0 ;;
    --no-firebase) DO_FIREBASE=0; DO_BUILD=0 ;;
    --no-build)    DO_BUILD=0 ;;
    --no-bump)     NOBUMP=1 ;;   # 버전 자동증가 끄기 (실패건 재빌드 등)
    --*)           echo "알 수 없는 옵션: $a"; exit 2 ;;
    *)             FILTER+=("$a") ;;
  esac
done

########################################
# 공통 함수
########################################
LOGDIR="$WORK/logs"
REPORT="$WORK/report.csv"
mkdir -p "$LOGDIR"
[ -f "$REPORT" ] || echo "shop_id,status,step,finished_at,log" > "$REPORT"

trim() { local s="$1"; s="${s#"${s%%[![:space:]]*}"}"; s="${s%"${s##*[![:space:]]}"}"; printf '%s' "$s"; }

in_filter() {
  [ ${#FILTER[@]} -eq 0 ] && return 0
  local x; for x in "${FILTER[@]}"; do [ "$x" = "$1" ] && return 0; done
  return 1
}

sed_i() { LC_ALL=C sed -i '' "$@"; }   # BSD(macOS) sed 인플레이스

# 텍스트 파일에서 문자열 일괄 치환 (바이너리/캐시 제외)
replace_token_everywhere() {
  local dir="$1" from="$2" to="$3"
  LC_ALL=C grep -rIl \
    --exclude-dir=.git --exclude-dir=build --exclude-dir=.dart_tool \
    --exclude-dir=.gradle --exclude-dir=Pods --exclude-dir=.symlinks \
    --exclude-dir=ephemeral --exclude-dir=.cxx \
    -- "$from" "$dir" 2>/dev/null | while IFS= read -r f; do
      sed_i "s/${from}/${to}/g" "$f"
  done
}

record() {  # shop_id status step
  echo "$1,$2,$3,$(date '+%Y-%m-%d %H:%M:%S'),$LOGDIR/$1.log" >> "$REPORT"
}

# 버전 이름 모양 검사: 숫자.숫자 (예 10.0, 1.3, 10.12 는 X → 소수 한 자리만)
valid_name() { [[ "$1" =~ ^[0-9]+\.[0-9]$ ]]; }
# 이름 +0.1.  단, 10 미만(1.x 등 옛 버전)은 10.0 으로 맞춤 (인수인계: "1.0인 애들은 10.0으로")
name_plus() { local n; if [ "${1%%.*}" -lt 10 ]; then echo "10.0"; return; fi; n="$(echo "scale=1; $1 + 0.1" | bc)"; case "$n" in .*) n="0$n" ;; esac; echo "$n"; }

# 안드로이드: "10.0+101" -> "10.1+102"
next_android() {
  local cur="$1" n c
  n="${cur%%+*}"; case "$cur" in *+*) c="${cur##*+}" ;; *) c="" ;; esac
  valid_name "$n" || { echo "ERR:안드 버전이름 모양 이상($cur)"; return; }
  [ -n "$c" ] && ! [[ "$c" =~ ^[0-9]+$ ]] && { echo "ERR:안드 버전코드가 숫자 아님($cur)"; return; }
  n="$(name_plus "$n")"; [ -n "$c" ] && c=$((c + 1))
  if [ -n "$c" ]; then echo "${n}+${c}"; else echo "$n"; fi
}

# iOS: "10.0+10.0" -> "10.1+10.1",  "10.4+11" -> "10.5+12"
next_ios() {
  local cur="$1" n b nn
  n="${cur%%+*}"; case "$cur" in *+*) b="${cur##*+}" ;; *) b="" ;; esac
  valid_name "$n" || { echo "ERR:iOS 버전 모양 이상($cur)"; return; }
  nn="$(name_plus "$n")"
  if [ -z "$b" ]; then echo "$nn"
  elif [ "$b" = "$n" ]; then echo "${nn}+${nn}"
  elif [[ "$b" =~ ^[0-9]+$ ]]; then echo "${nn}+$((b + 1))"
  else echo "ERR:iOS 빌드 모양 이상($cur)"; fi
}

# (원본 함수, 하위호환용으로 남김)
# "10.0+100" -> "10.1+101"  (name +0.1, code +1).  "+code" 없으면 name 만 올림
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

WRITEBACK="$WORK/.version_writeback"
BUILT="$WORK/built_versions.csv"
[ -f "$BUILT" ] || echo "shop_id,android_from,android_to,ios_from,ios_to,mode,at" > "$BUILT"

########################################
# 프리플라이트
########################################
[ -d "$SRC" ]      || { echo "원본 없음: $SRC"; exit 1; }
[ -f "$CSV" ]      || { echo "CSV 없음: $CSV"; exit 1; }
command -v flutter      >/dev/null || { echo "flutter 없음 (PATH 확인)"; exit 1; }
if [ "$DO_FIREBASE" = 1 ]; then
  command -v flutterfire >/dev/null || { echo "flutterfire 없음: dart pub global activate flutterfire_cli"; exit 1; }
  command -v firebase    >/dev/null || { echo "firebase CLI 없음: npm i -g firebase-tools"; exit 1; }
fi
if [ "$DO_BUILD" = 1 ] && [ ! -f "$KEYSTORE" ]; then
  echo "keystore 없음: $KEYSTORE"; exit 1
fi
command -v bc >/dev/null || { echo "bc 없음 (버전 계산에 필요)"; exit 1; }

########################################
# 한 개 샵 처리
########################################
process_shop() {
  local SHOP_ID="$1" PKG="$2" FB_ACCOUNT="$3" FB_PROJECT="$4" APP_NAME="$5" IOS_STORE_ID="$6" AVER="$7" IVER="$8" IOS_BUNDLE="${9:-}"
  [ -z "$IOS_BUNDLE" ] && IOS_BUNDLE="$PKG"
  local WRAP DEST LOG
  WRAP="$(dest_wrapper_for "$SHOP_ID")"
  DEST="$(dest_dir_for "$SHOP_ID")"
  LOG="$LOGDIR/$SHOP_ID.log"

  # 외부 업체 소스 등 "기본 소스로 대체하면 안 되는 샵": 프로젝트 폴더에 빈 파일 .원본유지 를 두면 --redo 여도 절대 다시 만들지 않음
  if [ -f "$DEST/.원본유지" ]; then
    echo "  = $SHOP_ID : .원본유지 표시 있음 — 기본 소스로 대체하지 않고 건너뜀"
    return 0
  fi
  if [ -f "$DEST/.shop_build_done" ] && [ "$REDO" = 0 ]; then
    echo "  = $SHOP_ID : 이미 완료됨 (건너뜀, --redo 로 재실행)"
    return 0
  fi

  # 버전 자동증가 (안드/iOS 따로). --no-bump 면 CSV 값 그대로 사용. 비어 있으면 그 플랫폼 버전 안 건드림
  local A_FROM="$AVER" I_FROM="$IVER" VERSION_BUMPED=""
  if [ "$NOBUMP" = 0 ]; then
    [ -n "$AVER" ] && AVER="$(next_android "$AVER")"
    [ -n "$IVER" ] && IVER="$(next_ios "$IVER")"
  fi
  case "$AVER$IVER" in *ERR:*)
    echo "  ! $SHOP_ID : 버전 계산 불가 -> 건너뜀  [안드 ${A_FROM:-없음} -> ${AVER:-없음}] [iOS ${I_FROM:-없음} -> ${IVER:-없음}]"
    record "$SHOP_ID" "FAIL" "bad-version"
    return 1 ;;
  esac
  VERSION_BUMPED="$AVER"
  echo "  > $SHOP_ID  안드: ${A_FROM:-(안 건드림)} -> ${AVER:-(안 건드림)}   iOS: ${I_FROM:-(안 건드림)} -> ${IVER:-(안 건드림)}${IOS_BUNDLE:+   iOS번들: $IOS_BUNDLE}"

  echo "  > $SHOP_ID  ($PKG,  fb:$FB_PROJECT/$FB_ACCOUNT)  -> $DEST"
  : > "$LOG"

  (
    set -e
    exec >>"$LOG" 2>&1
    echo "==== $SHOP_ID  $(date) ===="

    # --- 1. 복사 (원본 유지, 빌드 캐시 제외) ---
    echo "[1/4] 복사"
    rm -rf "$DEST"
    mkdir -p "$WRAP"
    rsync -a \
      --exclude '.git/' --exclude 'build/' --exclude '.dart_tool/' \
      --exclude '.gradle/' --exclude '.cxx/' --exclude 'ios/Pods/' \
      --exclude 'ios/.symlinks/' --exclude '**/ephemeral/' \
      --exclude '.flutter-plugins' --exclude '.flutter-plugins-dependencies' \
      --exclude '*.iml' --exclude '.idea/' --exclude '.DS_Store' \
      --exclude 'ios/Flutter/Generated.xcconfig' \
      --exclude 'ios/Flutter/flutter_export_environment.sh' \
      "$SRC"/ "$DEST"/

    cd "$DEST"

    # --- 2. 치환 ---
    echo "[2/4] 치환  ($OLD_ID -> $SHOP_ID,  $OLD_PKG_PREFIX.$SHOP_ID -> $PKG)"
    # 2-1) 템플릿 이름 -> 샵아이디  (텍스트 전체)
    replace_token_everywhere "$DEST" "$OLD_ID" "$SHOP_ID"

    # 2-2) 패키지 prefix 교정  (com.example 샵 등).  <PKG_PREFIX>.<id> -> <PKG>
    local from="${OLD_PKG_PREFIX}.${SHOP_ID}"
    if [ "$from" != "$PKG" ]; then
      local kt; kt="$(find android/app/src/main/kotlin -name '*.kt')"
      for f in android/app/build.gradle ios/Runner.xcodeproj/project.pbxproj $kt; do
        [ -f "$f" ] && sed_i "s|${from}|${PKG}|g" "$f"
      done
    fi

    # 2-3) Kotlin MainActivity 패키지 선언/경로 정리
    local KT NEWDIR
    KT="$(find android/app/src/main/kotlin -name MainActivity.kt | head -1)"
    if [ -n "$KT" ]; then
      NEWDIR="android/app/src/main/kotlin/$(echo "$PKG" | tr '.' '/')"
      sed_i "1s|^package .*|package ${PKG}|" "$KT"
      if [ "$(dirname "$KT")" != "$NEWDIR" ]; then
        mkdir -p "$NEWDIR"
        mv "$KT" "$NEWDIR/MainActivity.kt"
        find android/app/src/main/kotlin -type d -empty -delete
      fi
    fi

    # 2-4) 앱 표시 이름 (CSV 에 app_name 있을 때만)
    if [ -n "$APP_NAME" ]; then
      sed_i 's|android:label="[^"]*"|android:label="'"$APP_NAME"'"|' android/app/src/main/AndroidManifest.xml
      sed_i 's|<string name="app_name">[^<]*</string>|<string name="app_name">'"$APP_NAME"'</string>|' android/app/src/main/res/values/strings.xml
      # Info.plist: CFBundleDisplayName 다음 줄의 <string> 값
      sed_i '/<key>CFBundleDisplayName<\/key>/{n;s|<string>[^<]*</string>|<string>'"$APP_NAME"'</string>|;}' ios/Runner/Info.plist
    fi

    # 2-5) iOS 스토어 ID (있을 때만)
    case "$IOS_STORE_ID" in [0-9]*) IOS_STORE_ID="id$IOS_STORE_ID" ;; esac
    if [ -n "$IOS_STORE_ID" ]; then
      sed_i 's|IOS_STORE_ID = "[^"]*"|IOS_STORE_ID = "'"$IOS_STORE_ID"'"|' lib/env/environ.dart
    fi

    # 2-5b) 버전 (v2: 안드/iOS 따로)
    if [ -n "$AVER" ]; then
      local VNAME VCODE
      VNAME="${AVER%%+*}"; case "$AVER" in *+*) VCODE="${AVER##*+}" ;; *) VCODE="" ;; esac
      echo "  안드 버전: name=$VNAME  code=${VCODE:-(유지)}"
      [ -n "$VNAME" ] && sed_i 's|versionName = "[^"]*"|versionName = "'"$VNAME"'"|' android/app/build.gradle
      [ -n "$VCODE" ] && sed_i 's|versionCode = [0-9][0-9]*|versionCode = '"$VCODE"'|' android/app/build.gradle
      # pubspec.yaml 은 안드 값 기준 (실제로는 build.gradle/Info.plist 값이 쓰임)
      # pubspec 은 x.y.z 형식만 허용 → 10.1+102 를 10.1.0+102 로 (예전엔 10.1+102 로 써서 flutter pub get 실패)
      [ -n "$VNAME" ] && [ -n "$VCODE" ] && sed_i 's|^version: .*|version: '"$VNAME"'.0+'"$VCODE"'|' pubspec.yaml
    fi
    if [ -n "$IVER" ]; then
      local INAME IBUILD
      INAME="${IVER%%+*}"; case "$IVER" in *+*) IBUILD="${IVER##*+}" ;; *) IBUILD="" ;; esac
      echo "  iOS 버전: name=$INAME  build=${IBUILD:-(유지)}"
      [ -n "$INAME" ]  && sed_i '/<key>CFBundleShortVersionString<\/key>/{n;s|<string>[^<]*</string>|<string>'"$INAME"'</string>|;}' ios/Runner/Info.plist
      [ -n "$IBUILD" ] && sed_i '/<key>CFBundleVersion<\/key>/{n;s|<string>[^<]*</string>|<string>'"$IBUILD"'</string>|;}' ios/Runner/Info.plist
    fi

    # 2-5c) iOS 번들ID가 안드로이드 패키지와 다를 때
    if [ "$IOS_BUNDLE" != "$PKG" ]; then
      echo "  iOS 번들ID: $PKG -> $IOS_BUNDLE"
      sed_i "s|PRODUCT_BUNDLE_IDENTIFIER = ${PKG};|PRODUCT_BUNDLE_IDENTIFIER = ${IOS_BUNDLE};|g; s|PRODUCT_BUNDLE_IDENTIFIER = ${PKG}\.RunnerTests;|PRODUCT_BUNDLE_IDENTIFIER = ${IOS_BUNDLE}.RunnerTests;|g" ios/Runner.xcodeproj/project.pbxproj
    fi

    # 2-6) 기존 Firebase 설정 제거 (다음 단계에서 재생성)
    rm -f android/app/google-services.json \
          ios/Runner/GoogleService-Info.plist \
          lib/firebase_options.dart \
          firebase.json \
          ios/firebase_app_id_file.json

    echo "  치환 후 잔여 '$OLD_ID' 검사:"
    LC_ALL=C grep -rIn --exclude-dir=.git --exclude-dir=build "$OLD_ID" . || echo "  (없음)"

    if [ "$DRYRUN" = 1 ] || { [ "$DO_FIREBASE" = 0 ] && [ "$DO_BUILD" = 0 ]; }; then
      echo "[완료] 복사+치환까지만 (Firebase/빌드 생략)"
      exit 0
    fi

    # --- 3. Firebase 연결 ---
    if [ "$DO_FIREBASE" = 1 ]; then
      echo "[3/4] flutterfire configure  -> $FB_PROJECT ($FB_ACCOUNT)"
      flutterfire configure \
        --project="$FB_PROJECT" \
        --account="$FB_ACCOUNT" \
        --platforms=android,ios \
        --android-package-name="$PKG" \
        --ios-bundle-id="$IOS_BUNDLE" \
        --yes
      test -f android/app/google-services.json
      test -f lib/firebase_options.dart
    fi

    # --- 4. 빌드 검증 (안드로이드) ---
    if [ "$DO_BUILD" = 1 ]; then
      echo "[4/4] flutter pub get + 릴리즈 빌드"
      flutter pub get
      "${BUILD_CMD[@]}"
      [ "${BUILD_APK:-0}" = 1 ] && flutter build apk --release
      ls -lh build/app/outputs/bundle/release/*.aab
      test -f build/app/outputs/bundle/release/app-release.aab
    fi

    echo "[완료] $SHOP_ID  $(date)"
  )
  local rc=$?

  if [ $rc -eq 0 ]; then
    if [ "$DRYRUN" = 1 ] || { [ "$DO_FIREBASE" = 0 ] && [ "$DO_BUILD" = 0 ]; }; then
      record "$SHOP_ID" "OK" "replace-only"
      echo "$SHOP_ID,$A_FROM,$AVER,$I_FROM,$IVER,dry-run,$(date '+%Y-%m-%d %H:%M:%S')" >> "$BUILT"
      echo "    OK (복사+치환)"
    else
      touch "$DEST/.shop_build_done"
      record "$SHOP_ID" "OK" "$([ "$DO_BUILD" = 1 ] && echo build || echo firebase)"
      # 실제 릴리즈 빌드 성공 시에만 CSV 버전 갱신 예약
      echo "$SHOP_ID,$A_FROM,$AVER,$I_FROM,$IVER,$([ "$DO_BUILD" = 1 ] && echo build || echo firebase),$(date '+%Y-%m-%d %H:%M:%S')" >> "$BUILT"
      echo "    OK${VERSION_BUMPED:+  (버전 $VERSION_BUMPED)}"
    fi
  else
    record "$SHOP_ID" "FAIL" "rc=$rc"
    echo "    실패 (rc=$rc)  로그: $LOG"
  fi
  return $rc
}

########################################
# 메인 루프
########################################
total=0; ok=0; fail=0; COLS=(shop_id package_name firebase_account firebase_project_id app_name ios_store_id version)
rm -f "$WRITEBACK"
while IFS= read -r line || [ -n "$line" ]; do
  line="${line%$'\r'}"
  case "$(trim "$line")" in ''|'#'*) continue ;; esac

  IFS=',' read -r -a F <<<"$line"
  if [ "$(trim "${F[0]}")" = "shop_id" ]; then      # 헤더: 칸 이름 -> 위치
    COLS=(); for i in "${!F[@]}"; do COLS+=("$(trim "${F[$i]}")"); done
    continue
  fi
  col() { local name="$1" i; for i in "${!COLS[@]}"; do [ "${COLS[$i]}" = "$name" ] && { trim "${F[$i]:-}"; return; }; done; }
  c_shop="$(col shop_id)"; c_pkg="$(col package_name)"; c_acct="$(col firebase_account)"
  c_proj="$(col firebase_project_id)"; c_name="$(col app_name)"; c_store="$(col ios_store_id)"
  c_aver="$(col android_version)"; c_iver="$(col ios_version)"; c_ibundle="$(col ios_bundle_id)"
  c_ver="$(col version)"
  # 예전 형식(version 한 칸): 안드/iOS 모두 version 값
  [ -z "$c_aver" ] && [ -z "$c_iver" ] && [ -n "$c_ver" ] && { c_aver="$c_ver"; c_iver="$c_ver"; }

  [ "$c_shop" = "shop_id" ] && continue          # 헤더
  [ -z "$c_shop" ] && continue
  in_filter "$c_shop" || continue

  if [ -z "$c_pkg" ] || { [ "$DO_FIREBASE" = 1 ] && { [ -z "$c_acct" ] || [ -z "$c_proj" ]; }; }; then
    echo "  ! $c_shop : 필수 컬럼 누락 (package_name / firebase_account / firebase_project_id) -> 건너뜀"
    record "$c_shop" "SKIP" "missing-columns"
    continue
  fi

  total=$((total+1))
  # (v2) if 조건 안에서 부르면 하위 셸의 set -e 가 무시돼 실패해도 OK 가 됨 → 따로 부르고 종료코드로 판단
  process_shop "$c_shop" "$c_pkg" "$c_acct" "$c_proj" "$c_name" "$c_store" "$c_aver" "$c_iver" "$c_ibundle"
  if [ $? -eq 0 ]; then
    ok=$((ok+1))
  else
    fail=$((fail+1))
  fi
done < "$CSV"

# 성공한 샵들의 새 버전을 CSV 에 반영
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
echo "======== 요약 ========"
echo " 처리 시도: $total   성공: $ok   실패: $fail"
echo " 리포트: $REPORT"
echo " 실패건만 재실행 예:  bash $0 --redo \$(awk -F, '\$2==\"FAIL\"{print \$1}' \"$REPORT\" | sort -u)"
[ $fail -eq 0 ]
