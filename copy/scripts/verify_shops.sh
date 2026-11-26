#!/usr/bin/env bash
#
# verify_shops.sh — make_shops_v2 + swap_assets 로 만든 샵 프로젝트에
#                   CSV 값이 제대로 들어갔는지 파일을 직접 열어서 검사 (읽기만 함, 아무것도 안 바꿈)
#
# 사용법:
#   bash scripts/verify_shops.sh                      # batches/current.csv 의 모든 샵
#   CSV=batches/ig19_이미지있음.csv bash scripts/verify_shops.sh
#   bash scripts/verify_shops.sh demoshop01 demoshop03  # 지정 샵만
#
# 검사 항목 (필수 4개 + 추가)
#   [필수] build.gradle      applicationId = package / versionName·versionCode = 다음 안드 버전
#   [필수] Info.plist        CFBundleShortVersionString·CFBundleVersion = 다음 iOS 버전 / 표시 이름 / URL 스킴
#   [필수] environ.dart      SHOP_KEY = shop_id / IOS_STORE_ID
#   [필수] firebase.json     projectId(안드·iOS·dart 3곳) = firebase_project_id
#   [추가] google-services.json / GoogleService-Info.plist  Firebase 설정 파일이 같은 프로젝트·패키지인지
#   [추가] project.pbxproj   iOS 번들 ID / pubspec.yaml version / AndroidManifest 이름·딥링크 / entitlements 딥링크 도메인
#   [추가] 템플릿 흔적       템플릿 이름 글자가 남았는지
#   [추가] 이미지            아이콘·스플래시가 업체 원본과 같은지 (템플릿 기본 이미지면 실패)
#   [추가] 생성 아이콘       iOS AppIcon 1024 + 안드 mipmap ic_launcher 가 템플릿이 아니고 기존 앱(ig_)과 같은지 (= 폰·Xcode 에 보일 아이콘)
#   [추가] AAB               업로드 파일이 있고 설정 수정 이후에 빌드됐는지 / 16KB 페이지 정렬
#   [추가] 인수인계 엑셀      MainActivity.kt 패키지 / targetSdk≥35 / strings.xml 이름·딥링크 / 웹뷰 userAgent Android 15
#   [추가] 기존 앱 대조      LIVE_APPS_DIR 의 ig_<샵>(지금 스토어에 나가 있는 앱)과 SHOP_KEY·패키지·Firebase·iOS 번들이 같은지
#
# 결과: 화면 + logs/verify_<시각>.csv  (샵별 PASS/FAIL, 실패 항목)
set -u
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="${D:-$DATA_DIR}"
CSV="${CSV:-$CURRENT_CSV}"; [[ "$CSV" = /* ]] || CSV="$D/$CSV"
OUT_BASE="${OUT_BASE:-$OUT_DIR}"
HD="$LIVE_APPS_DIR"
TEMPLATE="$TEMPLATE_DIR"
OUTCSV="$LOG_DIR/verify_$(date +%Y%m%d-%H%M%S).csv"

# ---- make_shops_v2.sh 와 같은 규칙으로 "기대하는 다음 버전"을 따로 계산 (스크립트 결과를 그대로 믿지 않으려고) ----
name_plus() { local n; if [ "${1%%.*}" -lt 10 ]; then echo "10.0"; return; fi
  n="$(echo "scale=1; $1 + 0.1" | bc)"; case "$n" in .*) n="0$n" ;; esac; echo "$n"; }
exp_android() { local cur="$1" n c; n="${cur%%+*}"; c="${cur#*+}"; [ "$c" = "$cur" ] && c=""
  echo "$(name_plus "$n")+$(( ${c:-0} + 1 ))"; }
exp_ios() { local cur="$1" n b nn; n="${cur%%+*}"; b="${cur#*+}"; [ "$b" = "$cur" ] && b=""; nn="$(name_plus "$n")"
  if [ -z "$b" ] || [ "$b" = "$n" ]; then echo "$nn+$nn"; else echo "$nn+$(( b + 1 ))"; fi; }

# ---- CSV 헤더 기반 읽기 ----
IFS=, read -r -a HDR < <(head -1 "$CSV" | tr -d '\r')
col() { local i; for i in "${!HDR[@]}"; do [ "${HDR[$i]}" = "$1" ] && { echo "${F[$i]:-}"; return; }; done; }

md5of() { [ -f "$1" ] && md5 -q "$1" || echo "-"; }
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }
json() { python3 -I -c "import json,sys
d=json.load(open(sys.argv[1]))
for k in sys.argv[2].split('/'): d=d[int(k)] if isinstance(d,list) else d[k]
print(d)" "$1" "$2" 2>/dev/null; }

echo "shop_id,결과,실패수,실패 항목" > "$OUTCSV"
total=0; pass=0
printf "\n검사 CSV: %s\n\n" "$CSV"

while IFS= read -r LINE || [ -n "$LINE" ]; do
  LINE="${LINE%$'\r'}"; IFS=, read -r -a F <<< "$LINE"   # 윈도우 줄바꿈(\r) 제거
  [ "${F[0]:-}" = "shop_id" ] && continue; [ -z "${F[0]:-}" ] && continue; [[ "${F[0]}" = \#* ]] && continue
  S="$(col shop_id)"
  if [ $# -gt 0 ] && ! printf '%s\n' "$@" | grep -qx "$S"; then continue; fi
  PKG="$(col package_name)"; FBP="$(col firebase_project_id)"; NAME="$(col app_name)"
  STORE="$(col ios_store_id)"; [[ "$STORE" =~ ^[0-9]+$ ]] && STORE="id$STORE"
  IOSB="$(col ios_bundle_id)"; [ -z "$IOSB" ] && IOSB="$PKG"
  AV="$(exp_android "$(col android_version)")"; IV=""; [ -n "$(col ios_version)" ] && IV="$(exp_ios "$(col ios_version)")"
  # iOS 없는 샵(안드만 배포): CSV 의 ios_version·ios_store_id 가 둘 다 비어 있으면 iOS 버전·스토어 ID 검사는 건너뜀 (기대값을 못 만들어 가짜 FAIL 이 났음)
  IOSLESS=0; [ -z "$(col ios_version)" ] && [ -z "$(col ios_store_id)" ] && { IOSLESS=1; IV="(iOS 없음: 검사 생략)"; }
  P="$OUT_BASE/new_$S/$S"; IG="$HD/ig_$S/$S"
  # 같은 샵의 ig_ 폴더가 여러 개면(ig_shop_a, ig_shop_b) firebase.json 이 가장 최근인 것 = 마지막에 배포한 것
  for c in "$HD/ig_${S}"*/"$S"; do [ -f "$c/firebase.json" ] && [ "$c/firebase.json" -nt "$IG/firebase.json" ] && IG="$c"; done
  total=$((total+1)); fails=(); oks=0
  chk() { # chk "항목" "실제" "기대"
    if [ "$2" = "$3" ]; then oks=$((oks+1)); else fails+=("$1: 실제[$2] 기대[$3]"); fi; }

  echo "▶ $S ($NAME)  기대 버전 안드 $AV / iOS $IV"
  if [ ! -d "$P" ]; then echo "   ✗ 프로젝트 폴더 없음: $P"; echo "$S,FAIL,1,프로젝트 없음" >> "$OUTCSV"; continue; fi

  # [필수] build.gradle
  G="$P/android/app/build.gradle"; [ -f "$G" ] || G="$P/android/app/build.gradle.kts"
  chk "build.gradle applicationId" "$(grep -m1 -o 'applicationId *=* *"[^"]*"' "$G" | sed 's/.*"\(.*\)"/\1/')" "$PKG"
  chk "build.gradle versionName"   "$(grep -m1 -o 'versionName *=* *"[^"]*"' "$G" | sed 's/.*"\(.*\)"/\1/')" "${AV%%+*}"
  chk "build.gradle versionCode"   "$(grep -m1 -oE 'versionCode *=* *[0-9]+' "$G" | grep -oE '[0-9]+$')" "${AV#*+}"
  # [추가] 인수인계 엑셀(플러터배포방법·시트11)에 나온 안드 항목
  NS="$(grep -m1 -o 'namespace *=* *"[^"]*"' "$G" | sed 's/.*"\(.*\)"/\1/')"
  KT="$(find "$P/android/app/src/main" -name MainActivity.kt 2>/dev/null | head -1)"
  chk "MainActivity.kt package = namespace" "$(grep -m1 '^package' "$KT" 2>/dev/null | awk '{print $2}')" "$NS"
  TS="$(grep -m1 -oE 'targetSdk *=* *[0-9]+' "$G" | grep -oE '[0-9]+$')"
  chk "targetSdk 35 이상(구글 API 레벨 요구)" "$([ "${TS:-0}" -ge 35 ] && echo O || echo "X($TS)")" "O"
  MS="$(grep -m1 -oE 'minSdk *=* *[0-9]+' "$G" | grep -oE '[0-9]+$')"
  chk "minSdk 24 이상(Play 업로드 오류 예방)" "$([ "${MS:-0}" -ge 24 ] && echo O || echo "X($MS)")" "O"
  SX="$P/android/app/src/main/res/values/strings.xml"
  chk "strings.xml app_name" "$(grep -m1 -o '<string name="app_name">[^<]*' "$SX" | sed 's/.*>//')" "$NAME"
  chk "strings.xml app_deeplink_scheme" "$(grep -m1 -o '<string name="app_deeplink_scheme">[^<]*' "$SX" | sed 's/.*>//')" "$S"
  chk "웹뷰 userAgent Android 15" "$(grep -l 'Linux; Android 15; wv' "$P/lib/activities/main_activity.dart" "$P/lib/activities/sub_activity.dart" 2>/dev/null | wc -l | tr -d ' ')" "2"
  # [필수] Info.plist
  PL="$P/ios/Runner/Info.plist"
  if [ "$IOSLESS" = 0 ]; then
  chk "Info.plist 버전(CFBundleShortVersionString)" "$(plist "$PL" CFBundleShortVersionString)" "${IV%%+*}"
  chk "Info.plist 빌드(CFBundleVersion)"          "$(plist "$PL" CFBundleVersion)" "${IV#*+}"
  fi
  chk "Info.plist 표시 이름"                      "$(plist "$PL" CFBundleDisplayName)" "$NAME"
  chk "Info.plist URL 스킴"                       "$(plist "$PL" CFBundleURLTypes:0:CFBundleURLSchemes:0)" "$S"
  # [필수] environ.dart
  E="$P/lib/env/environ.dart"
  chk "environ.dart SHOP_KEY"     "$(grep -m1 -o 'SHOP_KEY = "[^"]*"' "$E" | sed 's/.*"\(.*\)"/\1/')" "$S"
  [ "$IOSLESS" = 0 ] && chk "environ.dart IOS_STORE_ID" "$(grep -m1 -o 'IOS_STORE_ID = "[^"]*"' "$E" | sed 's/.*"\(.*\)"/\1/')" "$STORE"
  # [필수] firebase.json
  FJ="$P/firebase.json"
  chk "firebase.json 안드 projectId" "$(json "$FJ" flutter/platforms/android/default/projectId)" "$FBP"
  chk "firebase.json iOS projectId"  "$(json "$FJ" flutter/platforms/ios/default/projectId)" "$FBP"
  chk "firebase.json dart projectId" "$(python3 -I -c "import json,sys;print(json.load(open(sys.argv[1]))['flutter']['platforms']['dart']['lib/firebase_options.dart']['projectId'])" "$FJ" 2>/dev/null)" "$FBP"
  # [추가] Firebase 설정 파일 2개
  GS="$P/android/app/google-services.json"
  chk "google-services.json project_id" "$(json "$GS" project_info/project_id)" "$FBP"
  chk "google-services.json 패키지 포함" "$(python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));print('O' if any(c['client_info']['android_client_info']['package_name']==sys.argv[2] for c in d['client']) else 'X')" "$GS" "$PKG" 2>/dev/null)" "O"
  GI="$P/ios/Runner/GoogleService-Info.plist"
  chk "GoogleService-Info.plist BUNDLE_ID"  "$(plist "$GI" BUNDLE_ID)" "$IOSB"
  chk "GoogleService-Info.plist PROJECT_ID" "$(plist "$GI" PROJECT_ID)" "$FBP"
  # [추가] iOS 번들 / pubspec / AndroidManifest / entitlements
  chk "project.pbxproj iOS 번들 ID" "$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER = [^;]*' "$P/ios/Runner.xcodeproj/project.pbxproj" | grep -v RunnerTests | sed 's/.* = //' | sort -u | tr '\n' ' ' | sed 's/ $//')" "$IOSB"
  chk "pubspec.yaml version" "$(grep -m1 -E '^version:' "$P/pubspec.yaml" | awk '{print $2}')" "${AV%%+*}.0+${AV#*+}"
  M="$P/android/app/src/main/AndroidManifest.xml"
  chk "AndroidManifest 앱 이름"     "$(grep -m1 -o 'android:label="[^"]*"' "$M" | sed 's/.*"\(.*\)"/\1/')" "$NAME"
  chk "AndroidManifest 딥링크 스킴" "$(grep -o 'android:scheme="[^"]*"' "$M" | sed 's/.*"\(.*\)"/\1/' | grep -vx 'https\|http' | head -1)" "$S"
  chk "AndroidManifest 앱링크 도메인" "$(grep -c "android:host=\"$S.$LINK_DOMAIN\"" "$M" | awk '{print ($1>0)?"O":"X"}')" "O"
  chk "entitlements 앱링크 도메인" "$(grep -c "applinks:$S.$LINK_DOMAIN" "$P/ios/Runner/Runner.entitlements" 2>/dev/null | awk '{print ($1>0)?"O":"X"}')" "O"
  # [추가] 템플릿 흔적
  LEFT="$(grep -rIl "$TEMPLATE_NAME" "$P/lib" "$P/android/app/src" "$P/android/app/build.gradle"* "$P/ios/Runner" "$P/ios/Runner.xcodeproj" "$P/pubspec.yaml" "$P/firebase.json" 2>/dev/null | sed "s#$P/##" | tr '\n' ' ')"
  chk "템플릿 글자($TEMPLATE_NAME) 남음" "${LEFT:-없음}" "없음"
  # [추가] 이미지: 업체 원본과 같아야 하고, 템플릿 기본 이미지면 안 됨
  for k in icon splash; do
    SRC="$ASSETS_DIR/$S/$k.png"; [ -f "$SRC" ] || SRC="$ASSETS_DONE_DIR/$S/$k.png"; [ -f "$SRC" ] || SRC="$IG/assets/$k/$k.png"
    cur="$(md5of "$P/assets/$k/$k.png")"
    chk "$k.png = 업체 원본"     "$cur" "$(md5of "$SRC")"
    [ "$cur" = "$(md5of "$TEMPLATE/assets/$k/$k.png")" ] && fails+=("$k.png: 템플릿 기본 이미지 그대로")
  done
  # [추가] 실제 앱에 박히는 아이콘 (flutter_launcher_icons 결과물) — icon.png 만 바뀌고 생성이 안 되면 폰·Xcode 에 템플릿 아이콘이 뜸
  GEN_I="ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"
  GEN_A="$(ls "$P"/android/app/src/main/res/mipmap-*/ic_launcher.png 2>/dev/null | sed "s#$P/##")"
  for g in $GEN_I $GEN_A; do
    cur="$(md5of "$P/$g")"
    if [ "$cur" = "-" ]; then fails+=("생성 아이콘 없음: $g"); continue; fi
    if [ "$cur" = "$(md5of "$TEMPLATE/$g")" ]; then fails+=("생성 아이콘이 템플릿 그대로: $g (flutter_launcher_icons 안 돌았음)"); continue; fi
    if [ -f "$IG/$g" ]; then   # 파일 바이트는 생성기 버전마다 달라질 수 있어 "그림"으로 비교 + 투명 배경 여부 비교
      chk "생성 아이콘 그림 = 기존 앱: ${g##*/}(${g%/*})" "$(python3 -I "$SCRIPTS_DIR/img_same.py" "$IG/$g" "$P/$g")" "O"
      chk "생성 아이콘 투명배경 = 기존 앱: ${g##*/}(${g%/*})" "$(sips -g hasAlpha "$P/$g" | tail -1 | awk '{print $2}')" "$(sips -g hasAlpha "$IG/$g" | tail -1 | awk '{print $2}')"
    else oks=$((oks+1)); fi
  done
  # [추가] AAB
  A="$P/build/app/outputs/bundle/release/app-release.aab"
  if [ ! -f "$A" ]; then fails+=("AAB 없음 (빌드 안 됨)")
  elif [ "$A" -ot "$G" ] || [ "$A" -ot "$P/assets/icon/icon.png" ]; then fails+=("AAB가 설정·이미지 수정보다 오래됨 → 다시 빌드 필요")
  else oks=$((oks+1))
    # 16KB 페이지 지원(구글 요구): AAB 안 arm64 .so 의 LOAD 정렬이 16KB 이상인지
    chk "16KB 페이지 정렬(arm64 .so)" "$(python3 -I - "$A" <<'PY'
import sys, zipfile, struct
bad = []
with zipfile.ZipFile(sys.argv[1]) as z:
    for n in z.namelist():
        if n.startswith("base/lib/arm64-v8a/") and n.endswith(".so"):
            b = z.read(n); ph = struct.unpack_from("<Q", b, 0x20)[0]; es, num = struct.unpack_from("<HH", b, 0x36)
            al = [struct.unpack_from("<Q", b, ph + i * es + 0x30)[0] for i in range(num) if struct.unpack_from("<I", b, ph + i * es)[0] == 1]
            if al and min(al) < 16384: bad.append(n.split("/")[-1])
print("O" if not bad else "X(" + ",".join(bad) + ")")
PY
)" "O"
  fi
  # [추가] 기존 앱(ig_)과 대조 — 지금 스토어에 나가 있는 앱과 같은 가게·패키지·Firebase 인지
  if [ -d "$IG" ]; then
    echo "   (기존 앱 대조 기준: ${IG#$HD/})"
    chk "기존 앱 대조: SHOP_KEY" "$S" "$(grep -m1 -o 'SHOP_KEY = "[^"]*"' "$IG/lib/env/environ.dart" 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
    chk "기존 앱 대조: 안드 패키지" "$PKG" "$(grep -m1 -ho 'applicationId *=* *"[^"]*"' "$IG/android/app/build.gradle"* 2>/dev/null | sed 's/.*"\(.*\)"/\1/')"
    chk "기존 앱 대조: iOS 번들" "$IOSB" "$(grep -o 'PRODUCT_BUNDLE_IDENTIFIER = [^;]*' "$IG/ios/Runner.xcodeproj/project.pbxproj" 2>/dev/null | grep -v RunnerTests | sed 's/.* = //' | sort -u | tr '\n' ' ' | sed 's/ $//')"
    chk "기존 앱 대조: 서명 키(storeFile·keyAlias)" "$(grep -ho 'storeFile file("[^"]*")\|keyAlias *=* *"[^"]*"' "$G" | tr -d ' ' | tr '\n' ' ')" "$(grep -ho 'storeFile file("[^"]*")\|keyAlias *=* *"[^"]*"' "$IG/android/app/build.gradle"* 2>/dev/null | tr -d ' ' | tr '\n' ' ')"
    igfb="$(json "$IG/firebase.json" flutter/platforms/android/default/projectId)"
    [ -n "$igfb" ] && chk "기존 앱 대조: Firebase" "$FBP" "$igfb"
  else
    echo "   (LIVE_APPS_DIR 에 ig_$S 없음 → 기존 앱 대조 생략)"
  fi

  if [ ${#fails[@]} -eq 0 ]; then
    pass=$((pass+1)); echo "   ✅ PASS (${oks}개 항목 확인)"; echo "$S,PASS,0," >> "$OUTCSV"
  else
    echo "   ❌ FAIL ${#fails[@]}개 (통과 $oks)"; for f in "${fails[@]}"; do echo "      - $f"; done
    echo "$S,FAIL,${#fails[@]},\"$(printf '%s / ' "${fails[@]}" | sed 's/ \/ $//; s/"/'"'"'/g')\"" >> "$OUTCSV"
  fi
done < "$CSV"

echo; echo "======== 검사 요약: $total 개 중 PASS $pass / FAIL $((total-pass))"; echo "결과 파일: $OUTCSV"
[ "$pass" -eq "$total" ]
