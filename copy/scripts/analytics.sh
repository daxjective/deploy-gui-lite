#!/usr/bin/env bash
# analytics.sh <android|ios> 샵  — 폰에서 앱을 열고 Analytics 로그(📊)가 찍히는지 실시간 확인
#   폰 테스트 때 VS Code Debug Console 처럼
#     I/flutter (26706): 📊 Analytics event: app_open
#     I/flutter (26706): 📊 Analytics screen: /home
#     I/flutter (26706): 📊 Analytics screen: /Goods/Detail/SWE18509724
#   이 형태가 뜨는지 봐야 함. 앱에서 화면을 옮길 때마다 screen 줄이 더 쌓임.
#   예) bash $SCRIPTS_DIR/analytics.sh android demoshop02
#       bash $SCRIPTS_DIR/analytics.sh ios demoshop01
#   다 눌러 봤으면 엔터(아무 키) → 판정(PASS/FAIL) + 기록 파일 저장
#   안드: 폰에 앱이 없으면 자동으로 빌드·설치 (있으면 BUILD=1 로 강제 재설치)
#   폰이 여러 대면: DEVICE=<기기ID> bash ...
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
OS="$1"; S="$2"
[ "$OS" = android ] || [ "$OS" = ios ] || { echo "첫 칸은 android 또는 ios"; exit 1; }
[ -n "$S" ] || { echo "샵 아이디를 넣어주세요"; exit 1; }
P="$OUT_DIR/new_$S/$S"
[ -d "$P" ] || { echo "❌ $S: 프로젝트 없음 ($P)"; exit 1; }
ADB="$ADB_PATH"
# 새 앱을 폰에 "무조건 새로" 설치: 서명이 달라 거부되면(옛 스토어 앱 등) 옛 앱을 지우고 다시 설치. 성공해야 0 으로 끝남
inst_fresh() {   # $1=기기 $2=apk $3=패키지 $4=build.gradle (이번에 만든 버전을 읽는 곳)
  local dev="$1" apk="$2" pkg="$3" gr="$4" out hn hc wn wc nn nc
  hn="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionName=[^ ]+' | cut -d= -f2)"
  hc="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionCode=[0-9]+' | cut -d= -f2)"
  wn="$(grep -m1 -oE 'versionName *=* *"[^"]+"' "$gr" | sed 's/.*"\(.*\)"/\1/')"
  wc="$(grep -m1 -oE 'versionCode *=* *[0-9]+' "$gr" | grep -oE '[0-9]+$')"
  if [ -n "$hn" ]; then echo "  📱 폰에 깔려 있던 것: $hn ($hc)   →   🆕 이번에 설치: $wn ($wc)"
  else echo "  📱 폰에 깔려 있던 것: 없음   →   🆕 이번에 설치: $wn ($wc)"; fi
  out="$($ADB -s "$dev" install -r "$apk" 2>&1)"
  if echo "$out" | grep -q Failure; then
    echo "  🗑  덮어쓰기 거부(서명 다름 = 스토어에서 깐 앱 등) → 폰의 옛 앱 ${hn:-?} ($hc) 삭제하고 새로 설치"
    $ADB -s "$dev" uninstall "$pkg" >/dev/null 2>&1
    out="$($ADB -s "$dev" install "$apk" 2>&1)"
  elif [ -n "$hn" ]; then echo "  ↻ 같은 서명 → 삭제 없이 ${hn} → ${wn} 로 덮어씀"
  fi
  nn="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionName=[^ ]+' | cut -d= -f2)"
  nc="$($ADB -s "$dev" shell dumpsys package "$pkg" 2>/dev/null | grep -m1 -oE 'versionCode=[0-9]+' | cut -d= -f2)"
  if echo "$out" | grep -q Success; then echo "  ✅ 설치 완료: 폰에 이제 $nn ($nc)"; else echo "  ❌ 설치 실패: $(echo "$out" | tail -1)"; return 1; fi
}

mkdir -p "$LOG_DIR"
LOG="$LOG_DIR/analytics_${S}_${OS}_$(date +%Y%m%d-%H%M%S).txt"
PAT='Analytics|GA4|❌'

# ---- 끝내기: 엔터(아무 키)를 누르면 로그 보기를 멈추고 판정으로 감 (Ctrl+C 도 그대로 됨) ----
wait_any_key() {   # $1 = 같이 끌 프로세스(선택)
  read -r -s -n 1 </dev/tty 2>/dev/null || read -r -s -n 1
  [ -n "$1" ] && kill "$1" 2>/dev/null
  [ -n "$LPID" ] && { pkill -P "$LPID" 2>/dev/null; kill "$LPID" 2>/dev/null; }
  sleep 1
}

# ---- 판정: 엔터(또는 Ctrl+C) 누르면 실행 ----
summary() {
  trap - INT
  # iOS: 실시간 필터가 비는 경우가 있어(로그가 한꺼번에 늦게 들어옴) 원본(.raw)에서 다시 뽑아 판정
  if [ -n "${RAW:-}" ] && [ -f "$RAW" ]; then sleep 2; grep -E "$PAT|Error|error:" "$RAW" > "$LOG" 2>/dev/null; fi
  echo; echo "================ $S ($OS) 결과 ================"
  local open screens fails
  open=$(grep -c 'Analytics event: app_open' "$LOG" 2>/dev/null)
  screens=$(grep -c 'Analytics screen:' "$LOG" 2>/dev/null)
  fails=$(grep -c '❌' "$LOG" 2>/dev/null)
  echo "app_open : ${open:-0}회"
  echo "screen   : ${screens:-0}회"
  grep -oE 'Analytics screen: .*' "$LOG" | sed 's/^Analytics screen: /   → /'
  grep -oE 'Analytics event: .*' "$LOG" | grep -v app_open | sed 's/^Analytics event: /   ★ /'
  [ "${fails:-0}" -gt 0 ] && { echo "❌ 실패 줄 ${fails}개:"; grep '❌' "$LOG" | sed 's/^/   /'; }
  if [ "${open:-0}" -ge 1 ] && [ "${screens:-0}" -ge 1 ] && [ "${fails:-0}" -eq 0 ]; then
    R=PASS; echo "✅ PASS — app_open + screen 둘 다 찍힘"
  else
    R=FAIL; echo "❌ FAIL — app_open·screen 이 다 안 찍혔거나 실패 줄 있음 (이 화면을 Claude 에게)"
  fi
  echo "# $S $OS $R app_open=${open:-0} screen=${screens:-0} fail=${fails:-0}" >> "$LOG"
  echo "기록: $LOG"
  [ "$R" = PASS ]; exit $?          # phone.sh 가 결과를 모을 수 있게 PASS=0 / FAIL=1
}

# 테스트폰 (phone.sh 와 같은 값 — 폰 바꾸면 두 파일 다 고치기)
TEST_ANDROID_MODEL="$TEST_ANDROID_MODEL"
TEST_IPHONE="$TEST_IPHONE_ID"
python3 "$SCRIPTS_DIR/shop_info.py" "$S" "$OS"   # 앱 이름·shop_id·로그인 방식·아이디·비번 안내
echo "로그 기록: $LOG"
if [ "$OS" = android ]; then
  if [ -z "$DEVICE" ]; then   # 테스트폰(S8)만 — 다른 폰: DEVICE=<ID>
    for d in $($ADB devices | awk 'NR>1 && $2=="device"{print $1}'); do
      [ "$($ADB -s "$d" shell getprop ro.product.model 2>/dev/null | tr -d '\r')" = "$TEST_ANDROID_MODEL" ] && { DEVICE=$d; break; }
    done
  fi
  [ -n "$DEVICE" ] || { echo "❌ 테스트 안드 폰($TEST_ANDROID_MODEL)이 안 잡힘 → docs/사용법.md 의 폰 연결 절"; exit 1; }
  PKG="$(grep -m1 -oE 'applicationId *= *"[^"]+"' "$P/android/app/build.gradle" | sed 's/.*"\(.*\)"/\1/')"
  echo "폰: $DEVICE   앱: $PKG"
  # 폰에 깔린 버전이 이번에 만든 버전과 다르면(옛 스토어 앱 등) 새로 빌드·설치 — 같을 때만 건너뜀
  WANT="$(grep -m1 -oE 'versionCode *=* *[0-9]+' "$P/android/app/build.gradle" | grep -oE '[0-9]+$')"
  HAVE="$($ADB -s "$DEVICE" shell dumpsys package "$PKG" 2>/dev/null | grep -m1 -oE 'versionCode=[0-9]+' | grep -oE '[0-9]+$')"
  if [ -n "$BUILD" ] || [ "$HAVE" != "$WANT" ]; then
    echo "→ 빌드·설치 중 (몇 분 걸림)"
    ( cd "$P" && flutter build apk --release 2>&1 | tail -1 ) \
      && inst_fresh "$DEVICE" "$P/build/app/outputs/flutter-apk/app-release.apk" "$PKG" "$P/android/app/build.gradle" \
      || { echo "❌ 빌드/설치 실패"; exit 1; }
  fi
  # 앱을 완전히 껐다가 다시 켜야 app_open 이 새로 찍힘
  $ADB -s "$DEVICE" shell am force-stop "$PKG"
  $ADB -s "$DEVICE" logcat -c
  $ADB -s "$DEVICE" shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
  echo; echo "👉 폰에서 앱을 이리저리 눌러 보세요 (상품 상세, 장바구니 등). 끝나면 엔터(아무 키)"; echo
  trap summary INT
  # -v brief → 'I/flutter (26706): 📊 ...' 형태 (VS Code Debug Console 과 같음)
  ( $ADB -s "$DEVICE" logcat -v brief -s flutter:V \
      | grep --line-buffered -E "$PAT" | tee -a "$LOG" ) &
  LPID=$!
  wait_any_key
else
  if [ -z "$DEVICE" ]; then   # 테스트 아이폰만 — 다른 사람 아이폰이 잡혀 있어도 거기엔 안 깔림 (다른 폰: DEVICE=<ID>)
    flutter devices --machine 2>/dev/null | grep -q "$TEST_IPHONE" && DEVICE=$TEST_IPHONE
  fi
  [ -n "$DEVICE" ] || { echo "❌ 테스트 아이폰이 안 잡힘 → 배터리 40%↑·잠금 해제·같은 Wi-Fi (config.env 의 TEST_IPHONE_ID 확인)"; exit 1; }
  echo "폰: $DEVICE"
  # iOS 릴리즈는 로그 통로(VM Service)가 빠져서 맥으로 print 가 안 넘어옴 → profile 모드로 실행.
  # (debug 모드는 무선 연결에서 mDNS 오류로 실패함)
  # 무선은 로그가 늦게 붙어서 main() 의 app_open 을 놓침
  #   → --start-paused 로 멈춘 채 시작 → 로그가 붙으면 VM Service 에 resume 보내서 출발
  RAW="$LOG.raw"
  echo "→ profile 모드로 빌드·실행 중 (몇 분 걸림, 앱이 뜨면 로그가 나오기 시작)"
  echo "👉 'app_open' 이 찍힌 다음 앱을 이리저리 눌러 보세요. 끝나면 엔터(아무 키)"; echo
  # 무선 아이폰은 flutter 가 Xcode 를 열어 실행함 → 앞 샵 프로젝트가 열려 있으면 엉뚱한 Runner 가 돌거나 멈춤 → 먼저 Xcode 끄기
  #   (보통 끄기는 "Stop Tasks?" 창이 떠서 멈춤 → 창 없이 바로 끔. 콘솔 도는 동안 Xcode 로 다른 작업 ❌)
  if pgrep -xq Xcode; then echo "🔄 앞 샵 Xcode 창이 열려 있어 끔 (다른 샵 프로젝트와 섞이지 않게, Stop Tasks 창 없이)"
    pkill -x Xcode; for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -xq Xcode || break; sleep 1; done; pkill -9 -x Xcode 2>/dev/null; fi
  ( cd "$P" && flutter run --profile --start-paused -d "$DEVICE" ) > "$RAW" 2>&1 < /dev/null &
  FPID=$!
  ( until grep -q "Dart VM Service on" "$RAW" 2>/dev/null; do
      kill -0 $FPID 2>/dev/null || exit; sleep 2; done
    U="$(grep -m1 -oE 'available at: http://127\.0\.0\.1:[0-9]+/[^ ]*' "$RAW" | sed 's/available at: //; s#/$##')"
    ISO="$(curl -s "$U/getVM" | python3 -c 'import json,sys;print(json.load(sys.stdin)["result"]["isolates"][0]["id"])')"
    curl -s "$U/resume?isolateId=$ISO" >/dev/null && echo "▶ 로그 연결됨 → 앱 출발" ) &
  trap 'kill $FPID 2>/dev/null; summary' INT
  ( tail -n +1 -f "$RAW" | grep --line-buffered -E "$PAT|Error|error:|Running Xcode|Xcode build done|Installing and launching|Dart VM Service on" | tee -a "$LOG" ) &
  LPID=$!
  wait_any_key "$FPID"
fi
summary
