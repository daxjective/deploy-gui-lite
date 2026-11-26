#!/usr/bin/env bash
# phone.sh <android|ios> 샵1 샵2 ...  — 연결된 폰에 여러 샵 앱을 한 번에 (릴리즈) 설치 + 실행
#   VS Code 안 열어도 됨. 설치가 다 끝나면 폰에서 하나씩 열어 보고 푸시 테스트.
#   예) bash $SCRIPTS_DIR/phone.sh android demoshop02 demoshop02
#       bash $SCRIPTS_DIR/phone.sh ios demoshop01
#   폰이 여러 대면: DEVICE=<기기ID> bash ... (기기ID 는 flutter devices 로 확인)
#   설치 후 바로 샵마다 콘솔(Analytics) 확인으로 이어짐 (analytics.sh, 엔터 → 다음 샵). 건너뛰기: CONSOLE=0 bash ...
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
set -o pipefail   # "빌드 | tail -1" 에서 빌드가 실패하면 실패로 잡히게 (없으면 tail 결과만 보고 OK 로 착각)
OS="$1"; shift
[ "$OS" = android ] || [ "$OS" = ios ] || { echo "첫 칸은 android 또는 ios"; exit 1; }
[ $# -gt 0 ] || { echo "샵 아이디를 넣어주세요"; exit 1; }
ADB="$ADB_PATH"

# ---- 폰 찾기 ----
# 테스트폰에만 설치 (다른 사람 폰이 잡혀 있어도 거기엔 안 깔림). 폰을 바꾸면 아래 두 줄만 고치기
TEST_ANDROID_MODEL="$TEST_ANDROID_MODEL"     # 테스트 안드 폰 모델명 (adb shell getprop ro.product.model). 무선 IP 는 $GALAXY_IP_FILE
TEST_IPHONE="$TEST_IPHONE_ID"                 # 테스트 아이폰 기기 ID (flutter devices 로 확인)
# 다른 폰으로 할 때(예: 카카오 로그인 되는 폰): DEVICE=<기기ID> bash ...  (ID 는 flutter devices)
if [ -z "$DEVICE" ]; then
  if [ "$OS" = android ]; then
    for d in $($ADB devices | awk 'NR>1 && $2=="device"{print $1}'); do
      [ "$($ADB -s "$d" shell getprop ro.product.model 2>/dev/null | tr -d '\r')" = "$TEST_ANDROID_MODEL" ] && { DEVICE=$d; break; }
    done
    [ -n "$DEVICE" ] || {
      echo "❌ 테스트 갤럭시 S8($TEST_ANDROID_MODEL)이 안 잡힘"
      echo "👉 ① 폰 잠금 해제 + 같은 Wi-Fi  ② $ADB connect $(cat $GALAXY_IP_FILE 2>/dev/null | tr -d '[:space:]'):5555  (IP 가 바뀌었으면 gip 새IP)"
      echo "👉 그래도 안 되면 케이블 꽂고 $ADB tcpip 5555 → 케이블 빼고 ② 다시  (배포/폰테스트_순서.md ⓪)"
      echo "   지금 잡힌 안드:"; $ADB devices | awk 'NR>1 && NF{print "   "$0}'
      exit 1; }
  else
    if flutter devices --machine 2>/dev/null | grep -q "$TEST_IPHONE"; then DEVICE=$TEST_IPHONE
    else
      echo "❌ 테스트 아이폰이 안 잡힘"
      echo "👉 ① 배터리 40%↑·저전력 끄기  ② 잠금 해제 + 화면 켜 두기  ③ 같은 Wi-Fi, Mac 랜선 빼기"
      echo "👉 그래도 안 되면 케이블로 한 번 꽂았다 빼기 (배터리 낮으면 꽂은 채로 진행)  (배포/폰테스트_순서.md ⓪)"
      echo "   지금 잡힌 아이폰:"; xcrun devicectl list devices 2>/dev/null | grep -E " available" | sed 's/^/   /'
      exit 1
    fi
  fi
fi
echo "폰: $DEVICE"

# 새 앱을 폰에 "무조건 새로" 설치: 서명이 달라 거부되면(옛 스토어 앱 등) 옛 앱을 지우고 다시 설치. 성공해야 0 으로 끝남
inst_fresh() {   # $1=기기 $2=apk $3=패키지 $4=build.gradle (이번에 만든 버전을 읽는 곳)
  local dev="$1" apk="$2" pkg="$3" gr="$4" out hn hc wn wc nn nc
  hn="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionName=[^ ]+' | cut -d= -f2)"
  hc="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionCode=[0-9]+' | cut -d= -f2)"
  wn="$(grep -m1 -oE 'versionName *=* *"[^"]+"' "$gr" | sed 's/.*"\(.*\)"/\1/')"
  wc="$(grep -m1 -oE 'versionCode *=* *[0-9]+' "$gr" | grep -oE '[0-9]+$')"
  if [ -n "$hn" ]; then echo "  📱 폰에 깔려 있던 것: $hn ($hc)   →   🆕 이번에 설치: $wn ($wc)"
  else echo "  📱 폰에 깔려 있던 것: 없음   →   🆕 이번에 설치: $wn ($wc)"; fi
  # FRESH=1(기본): 폰에 깔려 있으면 먼저 삭제하고 새로 설치 → 권한·로그인·푸시 토큰 초기화 상태로 테스트. FRESH=0 이면 덮어쓰기(-r)
  if [ "${FRESH:-1}" = 1 ] && [ -n "$hn" ]; then
    echo "  🗑  FRESH: 폰의 기존 앱 ${hn} ($hc) 삭제 후 새로 설치"
    $ADB -s "$dev" uninstall "$pkg" >/dev/null 2>&1
  fi
  out="$($ADB -s "$dev" install -r "$apk" 2>&1)"
  if echo "$out" | grep -q Failure; then
    echo "  🗑  덮어쓰기 거부(서명 다름 = 스토어에서 깐 앱 등) → 폰의 옛 앱 ${hn:-?} ($hc) 삭제하고 새로 설치"
    $ADB -s "$dev" uninstall "$pkg" >/dev/null 2>&1
    out="$($ADB -s "$dev" install "$apk" 2>&1)"
  elif [ -n "$hn" ] && [ "${FRESH:-1}" != 1 ]; then echo "  ↻ 같은 서명 → 삭제 없이 ${hn} → ${wn} 로 덮어씀"
  fi
  nn="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionName=[^ ]+' | cut -d= -f2)"
  nc="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionCode=[0-9]+' | cut -d= -f2)"
  if echo "$out" | grep -q Success; then echo "  ✅ 설치 완료: 폰에 이제 $nn ($nc)"; else echo "  ❌ 설치 실패: $(echo "$out" | tail -1)"; return 1; fi
}

# iOS 빌드: 성공하면 마지막 줄만, 실패하면 이유(서명 에러 등)를 풀어서 보여줌
ios_build() {
  local o rc; o="$(flutter build ios --release 2>&1)"; rc=$?
  if [ $rc -eq 0 ]; then echo "$o" | tail -1; return 0; fi
  echo "  ❌ $1 iOS 빌드 실패:"
  echo "$o" | grep -E "^Error \(Xcode\)|error:|Failed to build" | sort -u | sed 's/^/     /' | head -8
  if echo "$o" | grep -qiE "Provisioning profile|signing|certificate|Team|not available|bundle identifier"; then
    echo "  👉 iOS 서명 문제(이 샵 프로필이 없거나 다른 Apple 팀)"
    echo "     ① bash $SCRIPTS_DIR/xcode.sh $1  → Runner > Signing & Capabilities 에서 빨간 에러가 사라지는지"
    echo "     ② Team 을 바꿔도 에러면 그 팀 소유 앱(번들ID 가 다른 조직에 등록) → 관리자에게 문의 — 이 샵은 iOS 건너뛰고 안드만"
  fi
  return 1
}

LOG="$LOG_DIR/phone_$(date +%Y%m%d-%H%M%S).txt"; OKS=(); FAILS=()
for S in "$@"; do
  P="$OUT_DIR/new_$S/$S"
  [ -d "$P" ] || { echo "❌ $S: 프로젝트 없음"; FAILS+=("$S(없음)"); continue; }
  echo; echo "==== $S ($OS) ===="
  cd "$P" || continue
  if [ "$OS" = android ]; then
    PKG="$(grep -m1 -oE 'applicationId *= *"[^"]+"' android/app/build.gradle | sed 's/.*"\(.*\)"/\1/')"
    flutter build apk --release 2>&1 | tail -1 \
      && inst_fresh "$DEVICE" build/app/outputs/flutter-apk/app-release.apk "$PKG" android/app/build.gradle \
      && $ADB -s "$DEVICE" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 \
      && OKS+=("$S") || FAILS+=("$S")
  else
    PKG="$(grep -m1 -oE 'PRODUCT_BUNDLE_IDENTIFIER = [^;]+' ios/Runner.xcodeproj/project.pbxproj | awk '{print $3}')"
    ios_build "$S" \
      && { if [ "${FRESH:-1}" = 1 ]; then echo "  🗑  FRESH: 폰의 기존 앱 삭제(없으면 무시) 후 새로 설치"; xcrun devicectl device uninstall app --device "$DEVICE" "$PKG" >/dev/null 2>&1; fi; true; } \
      && flutter install --release -d "$DEVICE" 2>&1 | tail -1 \
      && { xcrun devicectl device process launch --device "$DEVICE" "$PKG" >/dev/null 2>&1; true; } \
      && OKS+=("$S") || FAILS+=("$S")
  fi
  echo "$S $OS $PKG $([[ " ${OKS[*]} " == *" $S "* ]] && echo 설치OK || echo 실패)" >> "$LOG"
done

echo; echo "================ 결과 ================"
echo "✅ 설치됨 ${#OKS[@]}: ${OKS[*]}"
[ ${#FAILS[@]} -gt 0 ] && echo "❌ 실패 ${#FAILS[@]}: ${FAILS[*]}  (위 오류를 Claude 에게)"
echo; echo "폰에서 하나씩 확인: ① 홈 화면 아이콘·이름 ② 열면 쇼핑몰 뜸 ③ 푸시"
# ---- 이어서 콘솔(Analytics) 확인: 샵마다 차례로, Ctrl+C 누르면 다음 샵 (건너뛰기: CONSOLE=0) ----
if [ "$CONSOLE" != 0 ] && [ ${#OKS[@]} -gt 0 ]; then
  echo; echo "📊 이어서 콘솔(Analytics) 확인 — app_open·screen 이 뜨는지 보고, 앱 눌러 본 뒤 엔터(아무 키) → 다음 샵"
  [ "$OS" = ios ] && echo "   (iOS 는 로그를 보려고 profile 모드로 다시 빌드 → 샵마다 몇 분)"
  trap ':' INT                      # Ctrl+C 는 analytics.sh 만 끝내고 phone.sh 는 계속
  CR=()
  for S in "${OKS[@]}"; do
    echo; echo "==== 📊 $S 콘솔 ===="
    DEVICE="$DEVICE" bash "$SCRIPTS_DIR/analytics.sh" "$OS" "$S" && CR+=("✅ $S") || CR+=("❌ $S")
  done
  trap - INT
  echo; echo "================ 콘솔 결과 ================"
  printf '  %s\n' "${CR[@]}"
  for x in "${CR[@]}"; do echo "$x 콘솔" >> "$LOG"; done
fi
echo "끝나면 배포_관리.xlsx 계획 시트 '폰 테스트'·'푸시 테스트' 칸에 O (또는 Claude 에게 말하기)"
echo "기록: $LOG"
