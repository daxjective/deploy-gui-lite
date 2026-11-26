#!/bin/bash
# 구글 플레이 배포 준비 — shop_id 하나 넣으면 (1) Play 콘솔 열기 (2) aab 폴더에서 파일 선택된 채로 열기 (3) 출시명·출시노트 출력+클립보드
#   bash play_deploy.sh demoshop01
# 이후 수동 단계는 실행 시 출력되는 체크리스트 참고
H="$(cd "$(dirname "$0")" && pwd)"
. "$H/_config.sh"
CSV="$LIST_CSV"
OUT=${OUT:-$OUT_DIR}
NOTE=${NOTE:-앱 안정화 업데이트}
S="$1"; [ -z "$S" ] && { echo "사용법: bash $0 <shop_id>"; exit 1; }

# CSV 에서 앱명 / Play 링크 / 현재 안드 버전 조회
IFS=$'\t' read -r NAME LINK CUR JUDGE < <(python3 -I - "$CSV" "$S" <<'E'
import csv,sys
for r in csv.DictReader(open(sys.argv[1],encoding="utf-8-sig")):
    if r["shop_id"]==sys.argv[2]:
        print("\t".join([r["app_name(최종)"],r["Play 링크"],r["안드 현재(Play)"],r["최종 판정"]])); break
E
)
[ -z "$LINK" ] && { echo "❌ CSV 에서 $S 못 찾음 (Play 링크 없음)"; exit 1; }

# aab 경로 + 빌드된 버전
D="$OUT/new_$S/$S"; AAB="$D/build/app/outputs/bundle/release/app-release.aab"
[ -f "$AAB" ] || { echo "❌ aab 없음: $AAB"; exit 1; }
VER=$(grep -m1 '^version:' "$D/pubspec.yaml" | sed 's/version: *//')   # 예: 10.6.0+106
NAMEV=${VER%%+*}; NAMEV=${NAMEV%.0}; CODE=${VER##*+}                    # 10.6 / 106
REL="$CODE ($NAMEV)"

echo "══ $S · $NAME ══  판정: $JUDGE"
echo "  Play 현재 : $CUR"
echo "  이번 빌드 : $VER   → 출시명: $REL"
echo "  aab       : $AAB ($(date -r "$AAB" '+%m/%d %H:%M') 빌드)"
[ "${CUR##*+}" -ge "$CODE" ] 2>/dev/null && echo "  ⚠️  빌드번호($CODE)가 Play 현재(${CUR##*+}) 이하 — 업로드 거부됨. 버전 확인!"

# 출시노트 = 클립보드 (출시명은 출력만; 필요하면 아래 줄 바꿔서 출시명 복사)
printf '<ko-KR>\n%s\n</ko-KR>' "$NOTE" | pbcopy
echo "  📋 출시노트 클립보드 복사됨: $NOTE   (출시명은 위 값 직접 입력)"

open -R "$AAB"                                   # Finder 에 aab 선택된 상태로 열기
open "${LINK/releases\/overview/tracks/production}"   # Play 콘솔 프로덕션 트랙

cat <<EOT

──────── 할 일 체크리스트 ($S · $NAME) ────────
 [1] Play 프로덕션 → [새 버전 만들기]
 [2] Finder 에서 선택된 aab 를 '앱 번들' 칸에 드래그, 업로드 완료 대기
 [3] 출시명: $REL  (직접 입력)
 [4] 출시 노트: ⌘V (클립보드에 <ko-KR> 태그 포함 복사돼 있음)
 [5] [다음] → 오류(빨강) 확인 → 출시율 100% → [저장]
     └ '지원 기기 N개 더 이상 지원 안 함' 오류는 [무시하고 계속하기] OK (minSdk 24 로 올렸기 때문)
 [6] 왼쪽 메뉴 '게시 개요' (…/publishing) 이동
 [7] '관리형 게시 사용 설정됨' 확인 (정상, 그대로 둠)
 [8] 빠른 검사(최대 14분) 끝날 때까지 대기
 [9] ★ 아래쪽 '변경사항이 아직 검토를 위해 제출되지 않음' 칸의
     파란 버튼 [검토를 위해 변경사항 1개 제출] 클릭 → 확인  ← 이것이 심사 제출
     (⚠ 위쪽 '게시 준비됨' 칸의 [변경사항 1개 게시] 는 지금 누르지 않음)
 [10] 심사 통과 알림(몇 시간~며칠) 후 → 게시 개요 '게시 준비됨' 칸
      [변경사항 N개 게시] 클릭 ← 이때 실제 사용자에게 배포됨
 [11] 스토어에서 버전 $NAMEV 확인, 배포 시트 기록
──────────────────────────────────────────────────
EOT
