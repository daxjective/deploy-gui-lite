#!/usr/bin/env bash
# console.sh - 콘솔 자동화 팩 입구 (선택 기능)
#
#   bash console.sh list                         기능 목록
#   bash console.sh <기능> [샵아이디 ...]         예) bash console.sh ios_category demoshop01
#
# 기본은 모의 실행입니다 (CONSOLE_MOCK=1): 크롬을 조작하지 않고, 실제와 같은 ✅ ⚠ ❌ 형식의 결과만 보여 줍니다.
# 실제로 크롬을 조작하려면 console_values.env 에 CONSOLE_MOCK=0 을 적고(macOS + Google Chrome 필요),
# 아래 "코드에 들어 있는 답" 표를 읽고 내 앱에 맞는지 확인한 뒤 CONSOLE_ACK=1 을 붙여 실행합니다.
#   CONSOLE_ACK=1 bash console.sh ios_age demoshop01
PACK="$(cd "$(dirname "$0")" && pwd)"
source "$PACK/_pack_env.sh"

FEATURES="android_status ios_status store_verify_asc store_verify_ios ios_prep ios_age ios_age_ads ios_china ios_category ios_privacy_price ios_new_info ios_review_info play_prep play_setup play_countries"

if [ -z "$1" ] || [ "$1" = list ] || [ "$1" = -h ] || [ "$1" = --help ]; then
  cat <<'TXT'
콘솔 자동화 기능 (읽기: 조회만 / 입력: 비어 있거나 맞지 않는 칸을 채움. 제출·게시 버튼은 어디에서도 누르지 않음)
  읽기  android_status      Play 콘솔 심사 단계 조회
  읽기  ios_status          App Store Connect 심사 단계 조회
  읽기  store_verify_asc    올리려던 버전이 심사 완료인지 (제출 이력)
  읽기  store_verify_ios    올리려던 버전이 공개 App Store 에 나왔는지 (인자: 대상.tsv 출력.csv)
  입력  ios_prep            새 버전 만들기, 빌드 선택, 수출 규정
  입력  ios_age             연령 등급 질문 + 심사에 추가
  입력  ios_age_ads         연령 등급의 광고 질문만 예로
  입력  ios_china           중국 본토 규정 질문 2개
  입력  ios_category        기본 카테고리
  입력  ios_privacy_price   앱 개인정보, 가격, 사용 가능 국가   (인자: 샵아이디=https://대표도메인 ...)
  입력  ios_new_info        설명·키워드·URL·저작권            (인자: 샵아이디=https://대표도메인 ...)
  입력  ios_review_info     심사 정보 복사                    (인자: 기준샵 대상샵 ...)
  입력  play_prep           새 버전 만들고 aab 올리기
  입력  play_setup          신규 앱 선언·스토어 등록정보      (인자: 샵 https://도메인 이메일 전화)
  입력  play_countries      프로덕션 국가를 모두 선택
TXT
  exit 0
fi

FEATURE="$1"; shift
case " $FEATURES " in *" $FEATURE "*) ;; *) echo "❌ 모르는 기능: $FEATURE   (bash console.sh list)"; exit 2 ;; esac

if [ "$CONSOLE_MOCK" != 0 ]; then
  echo "🧪 모의 실행: 크롬을 조작하지 않습니다 (CONSOLE_MOCK=1)"
  exec python3 -I "$PACK/mock/mock_console.py" "$FEATURE" "$@"
fi

# ---------------- 실제 모드 ----------------
[ "$(uname)" = Darwin ] || { echo "❌ 실제 모드는 macOS 와 Google Chrome 에서만 동작합니다 (AppleScript 사용)"; exit 1; }
command -v osascript >/dev/null || { echo "❌ osascript 없음"; exit 1; }
if [ "$CONSOLE_ACK" != 1 ]; then
  cat <<'TXT'
⚠ 실제 모드를 켜기 전에 아래를 읽어 주세요. 이 답들은 설정이 아니라 스크립트 안에 들어 있습니다.
  내 앱에 맞지 않으면 해당 스크립트를 직접 고치거나, 그 기능은 쓰지 마세요. (README 의 "코드에 들어 있는 답" 표)

  ios_age        연령 등급 질문 전부 '아니요/없음', 광고만 '예', 계산된 등급이 4+ 인지 확인
  ios_age_ads    광고 질문만 '예', 비어 있는 질문은 '아니요/없음'
  ios_china      중국 본토 질문 2개 (보안 평가 필요 기능, AIGC 서비스) 모두 '아니요'
  ios_privacy_price  데이터 수집 '예' · 기기 ID · 타사 광고/기타 목적 · 신원 연결 '아니요' · 추적 '예'
                 가격 0 (기준 국가 KRW) · 모든 국가에 판매
  ios_prep       수출 규정 '해당하지 않음', 출시 방식 '수동'
  play_setup     광고 아니요 · 앱 액세스 제한 없음 · 전체이용가 · 타겟 13세 이상 · 데이터 수집 안 함 ·
                 광고 ID 예 · 정부 앱 아니요 · 금융 기능 기타 · 건강 기능 없음
  play_countries 모든 국가/지역

  확인했으면:  CONSOLE_ACK=1 bash console.sh <기능> ...
TXT
  exit 3
fi
case "$FEATURE" in
  store_verify_ios) exec python3 -I "$PACK/real/store_verify_ios.py" "$@" ;;
  *) exec bash "$PACK/real/$FEATURE.sh" "$@" ;;
esac
