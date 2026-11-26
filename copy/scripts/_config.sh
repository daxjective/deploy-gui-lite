#!/usr/bin/env bash
# _config.sh - 모든 스크립트가 맨 위에서 불러 쓰는 경로 설정 (직접 실행하지 않음)
#
# 값을 정하는 순서(위가 이김):
#   1) 이미 설정된 환경변수            예) OUT_DIR=/다른/경로 bash make_shops_v2.sh
#   2) config.env 의 값               (찾는 순서: $DEPLOY_CONFIG -> 스크립트 폴더 옆 ../config.env)
#   3) 아래의 기본값(작업 폴더 DATA_DIR 아래 같은 이름)
# config.env 안의 상대 경로는 config.env 가 있는 폴더 기준으로 읽는다.
# 한 줄 형식은 KEY=값 (따옴표 없이, ${다른KEY} 와 ~ 사용 가능, # 로 시작하면 설명).

_CFG_DIR_SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
DEPLOY_CONFIG="${DEPLOY_CONFIG:-$_CFG_DIR_SCRIPTS/../config.env}"

_cfg_abs() {   # 상대 경로면 config.env 폴더 기준 절대 경로로
  case "$1" in
    "") echo "" ;;
    /*|~*|[A-Za-z]:*) echo "$1" ;;
    *) echo "$(cd "$(dirname "$DEPLOY_CONFIG")" && pwd)/${1#./}" ;;
  esac
}

if [ -f "$DEPLOY_CONFIG" ]; then
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%$'\r'}"
    case "$_line" in ''|\#*) continue ;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    _k="${_k//[[:space:]]/}"
    case "$_k" in ''|*[!A-Za-z0-9_]*) continue ;; esac
    [ -n "${!_k+x}" ] && continue             # 환경변수가 이미 있으면 그것이 이김
    _v="${_v/#\~/$HOME}"
    eval "_v=\"$_v\"" 2>/dev/null
    export "$_k=$_v"
  done < "$DEPLOY_CONFIG"
fi

# ---- 필수 ----
[ -n "${DATA_DIR:-}" ] || { echo "❌ DATA_DIR(작업 폴더)가 정해지지 않았어요. config.env 에 적거나 환경변수로 주세요 (설정 파일: $DEPLOY_CONFIG)"; exit 1; }
DATA_DIR="$(_cfg_abs "$DATA_DIR")"

# ---- 기본값: 작업 폴더 아래 ----
_def() { local k="$1" v="$2"; [ -n "${!k:-}" ] && export "$k=$(_cfg_abs "${!k}")" || export "$k=$v"; }
_def SCRIPTS_DIR     "$_CFG_DIR_SCRIPTS"
_def CURRENT_CSV     "$DATA_DIR/batches/current.csv"
_def ASSETS_DIR      "$DATA_DIR/assets"
_def ASSETS_DONE_DIR "${ASSETS_DIR}_완료"
_def OUT_DIR         "$DATA_DIR/out"
_def LOG_DIR         "$DATA_DIR/logs"
_def LIST_CSV        "$DATA_DIR/sheets/최종_전체187행.csv"
_def HOLD_CSV        "$DATA_DIR/sheets/업로드_보류.csv"
_def SHOPS_CSV       "$DATA_DIR/sheets/shops.csv"
_def SHEET_XLSX      "$DATA_DIR/sheets/배포_관리.xlsx"
_def TEMPLATE_DIR    "$DATA_DIR/template/apptemplate"
_def LIVE_APPS_DIR   "$DATA_DIR/live_apps"          # 이미 스토어에 나가 있는 앱(ig_<샵>)을 모아 둔 폴더 (선택, 없으면 대조 생략)
export DATA_DIR

# ---- 값(경로 아님) ----
export TEMPLATE_NAME="${TEMPLATE_NAME:-apptemplate}"        # 템플릿 프로젝트 안에서 샵 아이디로 바뀔 글자
export PKG_PREFIX="${PKG_PREFIX:-com.example}"             # 안드로이드 패키지 앞부분
export LINK_DOMAIN="${LINK_DOMAIN:-example.link}"          # 딥링크(앱링크) 도메인. <샵아이디>.<이 값>
export KEYSTORE_PATH="${KEYSTORE_PATH:-$HOME/keys/release.jks}"
export EXTRA_PATH="${EXTRA_PATH:-$HOME/.pub-cache/bin:/usr/local/bin:/opt/homebrew/bin}"
export ADB_PATH="${ADB_PATH:-$HOME/Library/Android/sdk/platform-tools/adb}"
export GALAXY_IP_FILE="${GALAXY_IP_FILE:-$HOME/.android_test_ip}"
export TEST_ANDROID_MODEL="${TEST_ANDROID_MODEL:-SM-XXXX}"   # adb shell getprop ro.product.model 값
export TEST_IPHONE_ID="${TEST_IPHONE_ID:-00000000-0000000000000000}"   # flutter devices 에 나오는 기기 ID
export APPLE_TEAM_ID="${APPLE_TEAM_ID:-}"
export TF_CHECK_SCRIPT="${TF_CHECK_SCRIPT:-}"               # TestFlight 중복 확인 스크립트(선택)
export XCODE_ARCHIVES_DIR="${XCODE_ARCHIVES_DIR:-$HOME/Library/Developer/Xcode/Archives}"
export DOWNLOADS="${DOWNLOADS:-$HOME/Downloads}"
