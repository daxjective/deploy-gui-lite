#!/usr/bin/env bash
# archive.sh 샵1 샵2 ...  — Xcode 의 Product > Archive 를 터미널로 (여러 샵 한 번에)
#   만든 Archive 는 Xcode Organizer 에 자동으로 뜸 → 거기서 [Distribute App] 만 누르면 업로드
#   예) bash $SCRIPTS_DIR/archive.sh demoshop01 demoshop02
#   업로드까지 터미널로:  UPLOAD=1 bash .../archive.sh demoshop01   (샵마다 y 확인 후 올림)
#
# 시작 전에 두 가지를 먼저 확인한다
#   ① 샵 아이디 검사 — 오타·경로가 섞여 있으면(예: shop_a) 아무것도 시작하지 않고 어느 것이 잘못인지 알려 줌
#   ①-2 처리할 샵을 '아이디 (앱 이름)' 으로 보여 주고, 배포 대상이 아니거나 업로드_보류.csv(HOLD_CSV)에 있는 샵은 막음 (FORCE_HOLD=1 로 무시)
#   ② TestFlight 확인 — 올릴 '버전·빌드'가 이미 TestFlight 에 있으면 그 샵은 Archive·업로드를 건너뜀 (TF_CHECK_SCRIPT 로 확인 스크립트를 지정한 때만. 없으면 수동 확인 안내만 출력)
#   업로드에 성공하면 logs/ios_uploads.csv 에 기록 (어디까지 했는지 나중에 보려고)
# 환경변수: ASSUME_YES=1 업로드 질문 생략(GUI 용) · UPLOAD=1 업로드까지 · CHECK_ONLY=1 확인만 하고 끝(Archive·업로드 안 함) · FORCE=1 TestFlight 확인 무시
#           CHECK_ALPHA=0 아이콘 투명 점검 건너뜀 · ALPHA_AUTOFIX=0 투명이면 자동 제거 대신 그 샵을 건너뜀
#           CHECK_TF=0 TestFlight 확인 건너뜀 · SKIP_INVALID=1 잘못된 샵은 빼고 나머지만 진행
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
TFC="${TF_CHECK_SCRIPT:-}"   # TestFlight 중복 확인 스크립트(선택). 없으면 건너뛰고 수동 확인 안내만 출력
LEDGER="$LOG_DIR/ios_uploads.csv"
ALPHA="$SCRIPTS_DIR/icon_alpha.sh"
[ $# -gt 0 ] || { echo "샵 아이디를 넣어주세요"; exit 1; }

# ── ① 샵 아이디 검사 ─────────────────────────────────────
OKSHOPS=(); BAD=()
for S in "$@"; do
  if [ -d "$OUT_DIR/new_$S/$S/ios" ]; then OKSHOPS+=("$S"); continue; fi
  HINT=""
  case "$S" in */*) HINT=" — 경로가 들어갔어요 (샵 아이디만 넣어요)";; esac
  if [ -z "$HINT" ]; then
    for d in "$D"/out/new_*; do
      id="${d##*/new_}"
      if [ "$S" != "$id" ] && [[ "$S" == "$id"* ]]; then HINT=" — '$id' 뒤에 '${S#$id}' 가 붙었어요 (띄어쓰기 빠짐? 명령이 같은 줄에 이어 붙었나요?)"; break; fi
    done
  fi
  echo "❌ $S: iOS 프로젝트 없음$HINT"
  BAD+=("$S")
done
if [ ${#BAD[@]} -gt 0 ]; then
  if [ "$SKIP_INVALID" = 1 ]; then echo "⚠ 잘못된 ${#BAD[@]}개는 빼고 진행: ${BAD[*]}"
  else echo "⛔ 잘못된 샵이 있어 아무것도 시작하지 않았어요. 고쳐서 다시 실행하거나, 맞는 것만 하려면 SKIP_INVALID=1 로 실행"; exit 1; fi
fi
[ ${#OKSHOPS[@]} -gt 0 ] || { echo "진행할 샵이 없어요"; exit 1; }

# ── ①-2 처리할 샵(아이디 + 앱 이름)을 보여 주고, 배포 대상이 아니거나 '업로드 보류' 인 샵은 막음 ─────────
LISTCSV="$LIST_CSV"
HOLDCSV="$HOLD_CSV"   # shop_id,reason,date — 올리면 안 되는 샵
INFO=$(python3 -I - "$LISTCSV" "$HOLDCSV" "${OKSHOPS[@]}" <<'PY'
import csv, sys
rows = {r["shop_id"]: r for r in csv.DictReader(open(sys.argv[1], encoding="utf-8-sig"))}
hold = {}
try:
    for r in csv.DictReader(open(sys.argv[2], encoding="utf-8-sig")):
        hold[r["shop_id"]] = r.get("reason", "")
except Exception:
    pass
for s in sys.argv[3:]:
    r = rows.get(s)
    name = r["app_name(최종)"] if r else "?"
    j = r["최종 판정"] if r else "목록에 없음"
    if s in hold:
        print(f"BLOCK|{s}|{name}|⏸ 업로드 보류 — {hold[s]}")
    elif not j.startswith("배포 가능"):
        print(f"BLOCK|{s}|{name}|⛔ 배포 대상 아님 ({j})")
    else:
        print(f"OK|{s}|{name}|")
PY
)
echo; echo "▶ 이번에 처리할 샵 (아이디 · 앱 이름)"
echo "$INFO" | while IFS='|' read -r k s n why; do if [ "$k" = OK ]; then echo "   • $s  ($n)"; else echo "   ⛔ $s  ($n)  $why"; fi; done
BLOCKED=($(echo "$INFO" | awk -F'|' '$1=="BLOCK"{print $2}'))
if [ ${#BLOCKED[@]} -gt 0 ] && [ "$FORCE_HOLD" != 1 ]; then
  if [ "$SKIP_INVALID" = 1 ]; then
    echo "⚠ 막힌 ${#BLOCKED[@]}개는 빼고 진행: ${BLOCKED[*]}"
    NEW=(); for S in "${OKSHOPS[@]}"; do case " ${BLOCKED[*]} " in *" $S "*) ;; *) NEW+=("$S");; esac; done; OKSHOPS=("${NEW[@]}")
  else
    echo "⛔ 막힌 샵이 있어 아무것도 시작하지 않았어요 (${BLOCKED[*]}). 빼고 다시 실행하거나 SKIP_INVALID=1 로 나머지만 진행. 정말 올릴 거면 FORCE_HOLD=1"; exit 1
  fi
fi
[ ${#OKSHOPS[@]} -gt 0 ] || { echo "진행할 샵이 없어요"; exit 1; }

# ── ② TestFlight 에 이미 있는지 확인 ─────────────────────
SKIPPED=(); TODO=()
if [ "$CHECK_TF" != 0 ] && [ "$FORCE" != 1 ] && [ -f "$TFC" ]; then
  echo; echo "▶ TestFlight 에 이미 올라갔는지 확인 (${#OKSHOPS[@]}개, 크롬 사용)"
  TFR=$(TF_MACHINE=1 bash "$TFC" "${OKSHOPS[@]}")
  echo "$TFR" | grep -v '^@@'
  for S in "${OKSHOPS[@]}"; do
    L=$(echo "$TFR" | grep "^@@$S|" | head -1)
    case "$L" in
      *"|EXISTS|"*) SKIPPED+=("$S") ;;
      *"|MISSING|"*) TODO+=("$S") ;;
      *) # 확인 못 함: 업로드까지 하는 경우엔 한 번 더 물어봄
         if [ "$UPLOAD" = 1 ]; then
           read -r -p "  ⚠ $S: TestFlight 확인 못 함 — 그래도 진행할까요? (y/n) " yn0
           [ "$yn0" = y ] && TODO+=("$S") || SKIPPED+=("$S")
         else TODO+=("$S"); fi ;;
    esac
  done
else
  TODO=("${OKSHOPS[@]}")
  # TestFlight 중복 확인 스크립트(TF_CHECK_SCRIPT)가 없으면 이 도구는 확인하지 않는다 → 수동 확인 안내
  [ "$CHECK_TF" != 0 ] && [ -z "$TFC" ] && echo "ℹ 같은 버전·빌드가 TestFlight 에 이미 있는지는 이 스크립트가 확인하지 않아요. 올리기 전에 App Store Connect 의 TestFlight 에서 직접 확인하세요."
fi
if [ "$CHECK_ONLY" = 1 ]; then
  echo; echo "확인만 하고 끝냅니다 (CHECK_ONLY=1)."
  echo "올릴 샵 ${#TODO[@]}: ${TODO[*]}"; [ ${#SKIPPED[@]} -gt 0 ] && echo "⚠ 건너뜀(이미 TestFlight 에 있음/확인 못 함): ${SKIPPED[*]}"
  exit 0
fi
if [ ${#TODO[@]} -eq 0 ]; then
  echo; echo "⚠ 건너뜀(이미 TestFlight 에 있음): ${SKIPPED[*]}"; echo "→ 올릴 샵이 없어요. 다음: App Store Connect 에서 빌드 선택 (ios_deploy.sh ${SKIPPED[*]})"; exit 0
fi

AR="${XCODE_ARCHIVES_DIR:-$HOME/Library/Developer/Xcode/Archives}/$(date +%Y-%m-%d)"
mkdir -p "$AR"
cat > /tmp/davin_upload.plist <<'EOT'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>signingStyle</key><string>automatic</string>
  <!-- 같은 버전·빌드가 TestFlight 에 이미 있으면 Xcode 가 빌드 번호를 몰래 올려(10.2→11) 올려 버림 → 끄면 중복은 거절됨 -->
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOT
OKS=(); FAILS=(); UPLOADED=()
for S in "${TODO[@]}"; do
  P="$OUT_DIR/new_$S/$S"; A="$AR/${S}_$(date +%H%M).xcarchive"
  PL="$P/ios/Runner/Info.plist"; VV=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL"); BB=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PL")
  echo; echo "==== $S  iOS $VV ($BB) ===="
  # ②-2 재업로드 방지: 업로드 기록(ios_uploads.csv)에 같은 샵·버전·빌드가 있으면 건너뜀 (TestFlight 목록에 늦게 떠도 같은 빌드를 두 번 올리지 않게). FORCE=1 이면 무시
  if [ "$FORCE" != 1 ] && [ -f "$LEDGER" ] && awk -F, -v s="$S" -v v="$VV" -v b="$BB" '$1==s && $2==v && $3==b {f=1} END{exit !f}' "$LEDGER"; then
    echo "⏭ $S: iOS $VV ($BB) 는 이미 업로드한 기록이 있어 건너뜀 (logs/ios_uploads.csv). 빌드 번호를 올렸거나 정말 다시 올릴 거면 FORCE=1"; SKIPPED+=("$S"); continue
  fi
  # ③ 아이콘 투명 픽셀 점검 (몇 초) — 있으면 Archive(몇 분) 전에 자동으로 제거. Apple 이 업로드 때 "Invalid large app icon" 으로 거절하기 때문 (원본은 out/_icon_알파_원본백업/ 에 보관)
  if [ "$CHECK_ALPHA" != 0 ] && [ -f "$ALPHA" ] && bash "$ALPHA" check "$S" 2>&1 | grep -q "⚠ $S:"; then
    if [ "$ALPHA_AUTOFIX" = 0 ]; then echo "⛔ $S: 1024 아이콘에 투명 픽셀 — 건너뜀 (bash mobile-deploy-scripts/icon_alpha.sh fix $S 후 다시)"; FAILS+=("$S"); continue; fi
    echo "  🔧 $S: 1024 아이콘에 투명 픽셀 → 흰 배경으로 합쳐 제거 후 진행"
    bash "$ALPHA" fix "$S" 2>&1 | grep -E "🔧 $S|❌"
    bash "$ALPHA" check "$S" 2>&1 | grep -q "⚠ $S:" && { echo "❌ $S: 알파 제거 실패 — 건너뜀"; FAILS+=("$S"); continue; }
  fi
  ( cd "$P" && flutter build ios --release --config-only >/dev/null 2>&1 \
    && xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
         -destination 'generic/platform=iOS' -archivePath "$A" -allowProvisioningUpdates archive 2>&1 | grep -E "ARCHIVE (SUCCEEDED|FAILED)|error:" | head -5 )
  [ -d "$A" ] || { echo "❌ $S: Archive 실패"; FAILS+=("$S"); continue; }
  OKS+=("$S")
  if [ "$UPLOAD" = 1 ]; then
    if [ "$ASSUME_YES" = 1 ]; then yn=y; echo "  $S App Store Connect 에 업로드 (GUI 확인창에서 이미 동의 — 질문 생략)"
    else read -r -p "  $S App Store Connect 에 업로드할까요? (y/n) " yn; fi
    if [ "$yn" = y ]; then
      XO=$(xcodebuild -exportArchive -archivePath "$A" -exportOptionsPlist /tmp/davin_upload.plist \
             -exportPath "$AR/${S}_export" -allowProvisioningUpdates 2>&1)
      echo "$XO" | grep -E "EXPORT (SUCCEEDED|FAILED)|Upload|error" | head -5
      if echo "$XO" | grep -q "EXPORT SUCCEEDED"; then
        UPLOADED+=("$S"); [ -f "$LEDGER" ] || echo "shop_id,version,build,uploaded_at,archive" > "$LEDGER"
        echo "$S,$VV,$BB,$(date '+%F %T'),$A" >> "$LEDGER"; echo "  ✅ $S: 업로드 완료 (기록: logs/ios_uploads.csv)"
      else echo "  ❌ $S: 업로드 실패"; fi
    fi
  fi
done
echo
[ ${#SKIPPED[@]} -gt 0 ] && echo "⚠ 건너뜀(이미 TestFlight 에 있음/확인 못 함): ${SKIPPED[*]}"
echo "✅ Archive ${#OKS[@]}: ${OKS[*]}"; [ ${#FAILS[@]} -gt 0 ] && echo "❌ 실패: ${FAILS[*]} (오류를 Claude 에게)"
[ ${#UPLOADED[@]} -gt 0 ] && echo "✅ 업로드 ${#UPLOADED[@]}: ${UPLOADED[*]}  → TestFlight 처리 10~30분 뒤 iOS 준비 자동화"
echo "저장: $AR"
[ "$UPLOAD" = 1 ] || { [ -d "$A" ] && { echo "→ Xcode Organizer 를 엽니다. 샵 선택 → [Distribute App] → App Store Connect → Upload"; open "$A"; }; }
echo "업로드 후: App Store Connect 에서 빌드 선택 → 심사 제출 (버튼 누르기 전 확인)"
