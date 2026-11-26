#!/bin/bash
# 앱 아이콘(1024) 투명 픽셀 점검·제거 (알파 '채널'이 아니라 실제로 투명/반투명인 픽셀이 있어야 Apple 이 거부함) — "Invalid large app icon … can't be transparent or contain an alpha channel" 업로드 오류용
#   bash icon_alpha.sh check <shop_id ...>     점검만 (아무것도 안 바꿈)      예) bash icon_alpha.sh check demoshop01 demoshop02
#   bash icon_alpha.sh check all               out/new_* 전부 점검
#   bash icon_alpha.sh fix   <shop_id ...>     알파 있는 샵만 흰 배경으로 합쳐 알파 제거 (원본은 out/_icon_알파_원본백업/ 에 보관)
# 고치는 건 Icon-App-1024x1024@1x.png 한 장뿐 (Apple 이 검사하는 파일). 투명 부분은 '흰색'이 됨 → 다른 색이 필요하면 직접 이미지 교체
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)/_config.sh"
OUT=${OUT:-$OUT_DIR}
MODE=$1; shift
[ "$MODE" = check ] || [ "$MODE" = fix ] || { echo "사용법: bash $0 check|fix <shop_id ...|all>"; exit 1; }
[ $# -eq 0 ] && { echo "샵 아이디를 넣어 주세요 (check 는 all 가능)"; exit 1; }
ALLMODE=0; if [ "$1" = all ]; then ALLMODE=1; [ "$MODE" = check ] || { echo "fix 는 샵을 직접 지정하세요 (all 불가)"; exit 1; }; SHOPS=($(ls "$OUT" | sed -n 's/^new_//p')); else SHOPS=("$@"); fi
icon() { echo "$OUT/new_$1/$1/ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/flatten.swift" <<'SW'
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
let a = CommandLine.arguments
guard a.count >= 3, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[1]) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { print("읽기 실패"); exit(1) }
let w = img.width, h = img.height
guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { print("컨텍스트 실패"); exit(1) }
ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
guard let out = ctx.makeImage(), let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, UTType.png.identifier as CFString, 1, nil) else { print("쓰기 실패"); exit(1) }
CGImageDestinationAddImage(dst, out, nil); print(CGImageDestinationFinalize(dst) ? "OK" : "저장 실패")
SW

cat > "$TMP/measure.swift" <<'SW'
import Foundation
import CoreGraphics
import ImageIO
let a = CommandLine.arguments
guard a.count >= 2, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[1]) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { print("-1"); exit(0) }
let w = img.width, h = img.height
var buf = [UInt8](repeating: 0, count: w*h*4)
let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
var n = 0; for i in stride(from: 3, to: buf.count, by: 4) { if buf[i] < 255 { n += 1 } }
print(n)
SW
swiftc -O "$TMP/measure.swift" -o "$TMP/measure" 2>/dev/null || { echo "❌ swiftc 없음(Xcode 필요)"; exit 1; }
HAS=(); NOICON=(); FIXED=(); FAIL=()
for S in "${SHOPS[@]}"; do
  F=$(icon "$S")
  if [ ! -f "$F" ]; then NOICON+=("$S"); echo "❔ $S: 1024 아이콘 파일 없음"; continue; fi
  N=$("$TMP/measure" "$F")
  if [ "$N" = -1 ]; then FAIL+=("$S"); echo "❌ $S: 이미지를 못 읽음"; continue; fi
  if [ "$N" = 0 ]; then [ $ALLMODE = 0 ] && echo "✅ $S: 투명한 픽셀 없음 (통과)"; continue; fi
  if [ "$MODE" = check ]; then HAS+=("$S"); echo "⚠ $S: 투명/반투명 픽셀 ${N}개 → 업로드 시 거부됨 (bash $0 fix $S)"; continue; fi
  mkdir -p "$OUT/_icon_알파_원본백업"; cp -n "$F" "$OUT/_icon_알파_원본백업/${S}_Icon-App-1024x1024@1x.png"
  if swiftc -O "$TMP/flatten.swift" -o "$TMP/flatten" 2>/dev/null || [ -x "$TMP/flatten" ]; then
    if "$TMP/flatten" "$F" "$TMP/$S.png" >/dev/null && cp "$TMP/$S.png" "$F" && [ "$("$TMP/measure" "$F")" = 0 ]; then
      FIXED+=("$S"); echo "🔧 $S: 알파 제거 완료 (원본: $OUT/_icon_알파_원본백업/${S}_Icon-App-1024x1024@1x.png)"
    else FAIL+=("$S"); echo "❌ $S: 변환 실패 — 원본은 그대로"; fi
  else FAIL+=("$S"); echo "❌ $S: swiftc 없음(Xcode 필요)"; fi
done
echo
if [ "$MODE" = check ]; then
  echo "점검 ${#SHOPS[@]}개 — ⚠ 투명 픽셀 있음 ${#HAS[@]}개${HAS[*]:+: ${HAS[*]}}"
  [ ${#HAS[@]} -gt 0 ] && echo "→ 고치기: bash $0 fix ${HAS[*]}"
else
  echo "🔧 고침 ${#FIXED[@]}${FIXED[*]:+: ${FIXED[*]}} · ❌ 실패 ${#FAIL[@]}"
  [ ${#FIXED[@]} -gt 0 ] && echo "→ 다시 올리기: yes y | UPLOAD=1 bash $SCRIPTS_DIR/archive.sh ${FIXED[*]}"
fi

exit 0
