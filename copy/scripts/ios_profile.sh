#!/usr/bin/env bash
#
# ios_profile.sh <샵1> <샵2> ...  — iOS 개발 서명 프로필(iOS Team Provisioning Profile: <번들ID>) 만들기
#   언제: phone.sh ios 가 "Provisioning profile ... doesn't include the Push Notifications capability" 로 실패할 때
#   뭘 하나: Xcode 에 로그인된 계정으로 샵 전용 App ID + 개발 프로필을 자동 생성 (Xcode 에서 샵을 열어 Signing 을 자동 처리시키는 것과 같은 일)
#            xcodebuild ... -allowProvisioningUpdates build  (Archive 도 같은 옵션을 씀: archive.sh)
#   끝나면: bash phone.sh ios <샵> 다시. 이미 프로필이 있는 샵은 건너뜀.
#   주의: 설정한 Apple 개발자 팀(APPLE_TEAM_ID)에 App ID·프로필이 새로 생김. 팀이 다른 앱이면 실패하고 사유가 표에 나옴
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
D="$DATA_DIR"
[ $# -gt 0 ] || { echo "사용법: bash ios_profile.sh 샵1 샵2 ..."; exit 1; }
export PATH="$PATH:/usr/local/bin"
PROF="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
LOGD="$LOG_DIR/ios_profile"; mkdir -p "$LOGD"
has_profile() {   # 개발 프로필(aps=development)이 있고, 이 맥 키체인의 서명 인증서가 프로필에 들어 있으면 0 (인증서가 빠진 프로필이면 다시 만들어야 함: "doesn't include signing certificate" 에러)
  python3 - "$1" <<'PY'
import sys,glob,subprocess,plistlib,os,hashlib,re
b=sys.argv[1]
out=subprocess.run(["security","find-identity","-v","-p","codesigning"],capture_output=True,text=True).stdout
mine=set(re.findall(r"\b([0-9A-F]{40})\b",out))
for f in glob.glob(os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles/*.mobileprovision")):
    try:
        d=plistlib.loads(subprocess.run(["security","cms","-D","-i",f],capture_output=True).stdout); e=d["Entitlements"]
        if e.get("application-identifier","").split(".",1)[-1]==b and e.get("aps-environment")=="development" and e.get("com.apple.developer.associated-domains") and (not mine or any(hashlib.sha1(c).hexdigest().upper() in mine for c in d.get("DeveloperCertificates",[]))): sys.exit(0)
    except Exception: pass
sys.exit(1)
PY
}
OK=(); SKIP=(); FAIL=()
for S in "$@"; do
  P="$OUT_DIR/new_$S/$S"
  [ -d "$P/ios" ] || { echo "❌ $S: 프로젝트 없음"; FAIL+=("$S(없음)"); continue; }
  BID="$(grep -m1 -oE 'PRODUCT_BUNDLE_IDENTIFIER = [^;]+' "$P/ios/Runner.xcodeproj/project.pbxproj" | awk '{print $3}')"
  if has_profile "$BID"; then echo "⏭  $S ($BID): 개발 프로필 이미 있음"; SKIP+=("$S"); continue; fi
  echo "== $S ($BID) 프로필 만드는 중..."
  # Pods 가 없으면 Xcode 빌드가 "Unable to load contents of file list ... Pods-Runner-frameworks-Release-*.xcfilelist" 로 바로 실패 → 먼저 pod install
  [ -d "$P/ios/Pods" ] || ( cd "$P/ios" && LANG=en_US.UTF-8 pod install >/dev/null 2>&1 && echo "  (Pods 없어서 pod install 먼저 함)" )
  L="$LOGD/${S}_$(date +%m%d_%H%M).log"
  ( cd "$P/ios" && xcodebuild -workspace Runner.xcworkspace -scheme Runner -configuration Release \
      -destination 'generic/platform=iOS' -allowProvisioningUpdates build > "$L" 2>&1 )
  if grep -q "BUILD SUCCEEDED" "$L"; then echo "  ✅ $S: 프로필 생성"; OK+=("$S")
  else echo "  ❌ $S: $(grep -m2 -E 'error:|Error' "$L" | cut -c1-200)"; FAIL+=("$S"); fi
done
echo; echo "================ 결과 ================"
echo "✅ 생성 ${#OK[@]}: ${OK[*]}"; echo "⏭  건너뜀 ${#SKIP[@]}: ${SKIP[*]}"
[ ${#FAIL[@]} -gt 0 ] && echo "❌ 실패 ${#FAIL[@]}: ${FAIL[*]}  (로그: $LOGD)"
echo "다음: bash $SCRIPTS_DIR/phone.sh ios ${OK[*]} ${SKIP[*]}"
