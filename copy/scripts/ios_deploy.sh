#!/bin/bash
# 애플 배포 준비 — shop_id 하나 넣으면 App Store Connect 열기 + 올릴 버전/문구 출력 + 체크리스트
#   bash ios_deploy.sh demoshop01          (Archive/업로드는 별도: 아래 [A])
# 문구 바꾸기: NOTE="..." bash ios_deploy.sh 샵
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/_config.sh"
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
SC="$SCRIPTS_DIR"
NOTE=${NOTE:-앱 안정화 업데이트}
S="$1"; [ -z "$S" ] && { echo "사용법: bash $0 <shop_id>"; exit 1; }

IFS=$'\t' read -r NAME LINK CUR JUDGE < <(python3 -I - "$CSV" "$S" <<'P'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print("\t".join([r["app_name(최종)"],r["App Store 링크"],r["iOS 현재(App Store)"],r["최종 판정"]])); break
P
)
[ -z "$LINK" ] && { echo "❌ CSV 에서 $S 못 찾음 (App Store 링크 없음)"; exit 1; }

PL="$OUT/new_$S/$S/ios/Runner/Info.plist"
[ -f "$PL" ] || { echo "❌ iOS 프로젝트 없음: $PL"; exit 1; }
V="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PL")"; B="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PL")"

echo "══ $S · $NAME ══  판정: $JUDGE"
echo "  App Store 현재 : $CUR"
echo "  이번에 올릴 것 : $V ($B)   ← 버전 칸에 입력할 값: $V"
echo "  업데이트 내용  : $NOTE"
CMD="UPLOAD=1 bash $SC/archive.sh $S"
printf '%s' "$CMD" | pbcopy; echo "  📋 [A] 빌드 업로드 명령 클립보드 복사됨 → 터미널에 ⌘V (이미 올렸으면 불필요)"
open "$LINK"

cat <<EOT

──────── 애플 체크리스트 ($S · $NAME) ────────
 [A] 빌드 올리기 — 클립보드의 명령을 터미널에 붙여넣고 y
     (이미 올렸으면 건너뜀. 확인: App Store Connect > TestFlight 탭에 $V ($B) 있는지)
     아이콘 확인이 필요하면: bash $SC/xcode.sh $S
 [B] 업로드 후 처리(Processing) 10~30분 대기 — TestFlight 에서 '제출 준비 완료'면 OK
     └ 'Deployment target too low (90068)' 경고는 2027-04 전까지는 무시 가능
 [C] App Store Connect → 왼쪽 'iOS 앱' 옆 [+] → 버전 $V 입력 → 만들기
 [D] '이 버전의 새로운 기능' = $NOTE  (직접 입력)
 [E] 빌드 섹션 [+] → 방금 올린 빌드 ($V / $B) 선택
     └ 수출 규정(암호화) 질문은 나오면 '해당하지 않음', 안 나오면 그대로 저장
 [F] 상단 [저장]
 [G] [심사에 추가] → 화면 안내대로 → ★ [심사에 제출]  ← 이것이 심사 제출
 [H] 심사 통과(보통 1~2일) 후 자동/수동 출시 설정대로 배포됨 → 스토어에서 $V 확인
──────────────────────────────────────────────────
EOT
