#!/usr/bin/env bash
# _pack_env.sh - 콘솔 자동화 팩의 공통 설정 (직접 실행하지 않고 source 해서 씀)
#
# 1) 경로: ../scripts/_config.sh 와 같은 규칙 (환경변수 > config.env > 기본값). DATA_DIR 이 없으면 여기서 멈춤.
# 2) 값(회사·앱 정책이 담긴 답, 문구, URL 조각): console_values.env 에서 읽음.
#      찾는 순서: $CONSOLE_VALUES -> 이 폴더의 console_values.env -> console_values.example.env
#      환경변수가 이미 있으면 그것이 이김.
# 3) 계정은 여기에 두지 않음. 크롬에 이미 로그인된 세션을 그대로 씀 (비밀번호·인증은 입력하지 않음).

_PACK_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_PACK_DIR/../scripts/_config.sh"

CONSOLE_VALUES="${CONSOLE_VALUES:-$_PACK_DIR/console_values.env}"
[ -f "$CONSOLE_VALUES" ] || CONSOLE_VALUES="$_PACK_DIR/console_values.example.env"
if [ -f "$CONSOLE_VALUES" ]; then
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%$'\r'}"
    case "$_line" in ''|\#*) continue ;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    _k="${_k//[[:space:]]/}"
    case "$_k" in ''|*[!A-Za-z0-9_]*) continue ;; esac
    [ -n "${!_k+x}" ] && continue
    _v="${_v/#\~/$HOME}"
    export "$_k=$_v"
  done < "$CONSOLE_VALUES"
fi

# ---- 기본값 (값 파일에 없을 때) ----
export CONSOLE_MOCK="${CONSOLE_MOCK:-1}"                              # 1=모의(크롬 안 건드림) 0=실제
export CONSOLE_ACK="${CONSOLE_ACK:-0}"                                # 실제 모드에서 '내 답이 맞다' 확인용
export CONSOLE_PRIVACY_PATH="${CONSOLE_PRIVACY_PATH:-/privacy}"       # 개인정보 처리방침 주소 = <대표 도메인> + 이 값
export CONSOLE_COPYRIGHT_HOLDER="${CONSOLE_COPYRIGHT_HOLDER:-Example Co.}"
export CONSOLE_RELEASE_NOTE="${CONSOLE_RELEASE_NOTE:-앱 안정화 업데이트}"
export CONSOLE_CONTENT_EMAIL="${CONSOLE_CONTENT_EMAIL:-demo@example.com}"
export CONSOLE_PLAY_USER_INDEX="${CONSOLE_PLAY_USER_INDEX:-0}"        # Play 콘솔 주소의 /u/<번호>/ (크롬에 로그인한 구글 계정 순번)
export CONSOLE_IOS_CATEGORY="${CONSOLE_IOS_CATEGORY:-SHOPPING}"       # App Store Connect 의 기본 카테고리 코드
export CONSOLE_STORE_COUNTRY="${CONSOLE_STORE_COUNTRY:-us}"           # 공개 스토어 조회 국가 (store_verify_ios.py)
export CONSOLE_LISTING_DIR="${CONSOLE_LISTING_DIR:-$DOWNLOADS}"       # 스토어 설명 txt 가 든 폴더들의 위치
export CONSOLE_LISTING_PREFIX="${CONSOLE_LISTING_PREFIX:-[LISTING]}"  # 설명 폴더 이름 앞부분. 폴더 이름 = <앞부분>...(<샵아이디>)
export CONSOLE_REPORT_DIR="${CONSOLE_REPORT_DIR:-$LOG_DIR/console_reports}"
export CONSOLE_ORDER_FILE="${CONSOLE_ORDER_FILE:-$DATA_DIR/sheets/sheet_order.txt}"   # 한 줄에 샵 아이디 하나. 없으면 목록 csv 순서로 자동 생성
export CONSOLE_UPLOADED_FILE="${CONSOLE_UPLOADED_FILE:-$LOG_DIR/ios_uploaded.txt}"    # iOS 업로드한 샵 목록. 없으면 ios_uploads.csv 에서 자동 생성

# ---- 실제 모드에서만: 보고서 폴더와, 없는 보조 파일 만들기 (모의 모드는 아무것도 쓰지 않음) ----
if [ "$CONSOLE_MOCK" = 0 ]; then
  mkdir -p "$CONSOLE_REPORT_DIR"
  if [ ! -f "$CONSOLE_ORDER_FILE" ]; then
    CONSOLE_ORDER_FILE="$CONSOLE_REPORT_DIR/.sheet_order.txt"
    python3 -I - "$LIST_CSV" "$CONSOLE_ORDER_FILE" <<'PY'
import csv, sys
seen, out = set(), []
for r in csv.DictReader(open(sys.argv[1], encoding="utf-8-sig")):
    s = r.get("shop_id", "")
    if not s or s in seen:
        continue
    seen.add(s)
    if r.get("최종 판정", "배포 가능") == "배포 가능":
        out.append(s)
open(sys.argv[2], "w", encoding="utf-8").write("\n".join(out) + "\n")
PY
    export CONSOLE_ORDER_FILE
  fi
  if [ ! -f "$CONSOLE_UPLOADED_FILE" ]; then
    CONSOLE_UPLOADED_FILE="$CONSOLE_REPORT_DIR/.ios_uploaded.txt"
    if [ -f "$LOG_DIR/ios_uploads.csv" ]; then
      awk -F, 'NR>1 && $1!="" {print $1}' "$LOG_DIR/ios_uploads.csv" | sort -u > "$CONSOLE_UPLOADED_FILE"
    else
      : > "$CONSOLE_UPLOADED_FILE"
    fi
    export CONSOLE_UPLOADED_FILE
  fi
fi
