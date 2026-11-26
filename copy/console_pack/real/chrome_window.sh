#!/usr/bin/env bash
# chrome_window.sh — 크롬 작업 창을 '정해진 프로필'에 새로 만들어 창 id 를 출력하는 함수 (다른 스크립트가 source 해서 씀)
#
#   source "$(dirname "${BASH_SOURCE[0]}")/chrome_window.sh"
#   W=$(chrome_new_window)
#
# 왜: AppleScript 의 `make new window` 는 '지금 맨 앞에 있는 프로필'에 창을 만든다.
#     프로필이 여러 개면 로그인 안 한 프로필에 열려서 "로그인이 풀렸다"처럼 보인다.
#
# 어느 프로필을 쓰나 (위에서부터 먼저 맞는 것):
#   0) 콘솔(App Store Connect·Play 콘솔) 탭이 열려 있는 크롬 창이 있으면 그 창과 같은 프로필 (CHROME_PROFILE 미지정일 때)
#   1) 환경변수 CHROME_PROFILE  — 프로필 폴더명(Default, Profile 1) 또는 크롬에 보이는 이름
#        예) CHROME_PROFILE=Work bash ios_category.sh demoshop01
#   2) 첫 번째 프로필(Default)
#   프로필 목록을 못 읽거나 창 열기에 실패하면 예전처럼 '맨 앞 프로필'에 연다.
#
# 확인: bash chrome_window.sh   → 사용될 프로필과 창 id 를 보여 주고 창을 닫는다

_chrome_profile_dir() {   # → 프로필 폴더명 (못 찾으면 빈 값)
  python3 - "$HOME/Library/Application Support/Google/Chrome/Local State" "${CHROME_PROFILE:-}" <<'PY' 2>/dev/null
import json, sys
try:
    cache = json.load(open(sys.argv[1], encoding="utf-8"))["profile"]["info_cache"]
except Exception:
    sys.exit(0)
want = sys.argv[2]
skip = {"Guest Profile", "System Profile"}
names = {d: v.get("name", "") for d, v in cache.items() if d not in skip}
def pick():
    if want:
        for d, n in names.items():
            if want in (d, n):
                return d
        return ""          # 지정했는데 없으면 조용히 다른 걸 고르지 않고 비움(아래에서 안내)
    if "Default" in names:
        return "Default"
    return sorted(names)[0] if names else ""
print(pick())
PY
}

_chrome_window_ids() {
  osascript -e 'tell application "Google Chrome"
set o to ""
repeat with w in windows
set o to o & (id of w) & linefeed
end repeat
return o
end tell' 2>/dev/null | sed '/^$/d'
}

# 크롬 본체가 2개 이상 떠 있으면(예: 다른 용도의 --remote-debugging-port 크롬) AppleScript 가 엉뚱한 쪽에 붙는다.
#   → 로그인 안 된 다른 크롬에 창·탭이 열려 "로그인이 풀렸다"처럼 보임. 이 경우 창을 열지 않고 안내만 하고 멈춘다.
#   (예외로 그래도 쓰려면 CHROME_ALLOW_MULTI=1)
# 평소 크롬(옵션 없이 띄운 본체)의 프로세스 id — 다른 용도의(--remote-debugging-port/--user-data-dir)은 제외. 없으면 빈 값
chrome_main_pid() {
  ps -eo pid,args | awk '/^ *[0-9]+ \/Applications\/Google Chrome.app\/Contents\/MacOS\/Google Chrome$/{print $1; exit}'
}

_chrome_multi_check() {
  [ "${CHROME_ALLOW_MULTI:-0}" = 1 ] && return 0
  local n
  n=$(ps -eo args | grep -c "^/Applications/Google Chrome.app/Contents/MacOS/Google Chrome\( \|$\)")
  [ "${n:-1}" -le 1 ] && return 0
  # 여러 개여도 AppleScript 가 붙은 크롬에 SA 로그인 탭이 보이면 제대로 붙은 것 → 진행
  [ -n "$(_chrome_sa_window)" ] && return 0
  echo "⛔ 크롬 본체가 ${n}개 떠 있고(다른 용도의 등), 지금 AppleScript 가 붙은 크롬에는 SA 탭이 없습니다." >&2
  echo "   → SA 에 로그인된 평소 크롬 창을 한 번 클릭해 맨 앞으로 가져온 뒤 다시 실행하세요. (그래도 안 되면 자동화용 크롬을 닫기)" >&2
  return 1
}

# 콘솔 로그인이 살아 있는 탭이 열린 크롬 창을 찾아 그 창의 id 를 출력 (없으면 빈 값)
#   SA 는 로그인한 프로필에서만 동작하는데, 프로필이 여러 개면 엉뚱한 프로필에 창이 열려 로그인이 풀려 보인다.
#   → 그 탭이 있는 창을 맨 앞으로 올린 뒤 새 창을 만들면 같은 프로필에 열린다. 패턴은 CHROME_LOGIN_MATCH(기본 appstoreconnect.apple.com|play.google.com)
_chrome_sa_window() {
  osascript - "${CHROME_LOGIN_MATCH:-appstoreconnect.apple.com|play.google.com}" <<'A' 2>/dev/null
on run argv
  set pats to my splitBy(item 1 of argv, "|")
  tell application "Google Chrome"
    repeat with w in windows
      repeat with t in tabs of w
        set u to URL of t
        repeat with p in pats
          if u contains (p as text) then return id of w
        end repeat
      end repeat
    end repeat
  end tell
  return ""
end run
on splitBy(s, d)
  set AppleScript's text item delimiters to d
  set r to text items of s
  set AppleScript's text item delimiters to ""
  return r
end splitBy
A
}

_chrome_new_window_raw() {
  local dir old new i sa
  # 0) 콘솔 로그인 탭이 열린 창이 있으면 그 프로필에 새 창 (CHROME_PROFILE 로 직접 지정했으면 그쪽이 우선)
  if [ -z "${CHROME_PROFILE:-}" ]; then
    sa="$(_chrome_sa_window)"
    if [ -n "$sa" ]; then
      osascript -e "tell application \"Google Chrome\" to set index of window id $sa to 1" -e 'tell application "Google Chrome" to activate' >/dev/null 2>&1
      sleep 0.7
      new="$(osascript -e 'tell application "Google Chrome" to set w to make new window
tell application "Google Chrome" to return id of w' 2>/dev/null)"
      [ -n "$new" ] && { echo "콘솔 로그인 탭이 있는 창의 프로필에 새 창을 엽니다" >&2; echo "$new"; return; }
    fi
  fi
  dir="$(_chrome_profile_dir)"
  if [ -z "$dir" ]; then
    [ -n "${CHROME_PROFILE:-}" ] && echo "⚠ CHROME_PROFILE='$CHROME_PROFILE' 프로필을 못 찾음 → 맨 앞 프로필에 엽니다" >&2
    osascript -e 'tell application "Google Chrome" to set w to make new window
tell application "Google Chrome" to return id of w' 2>/dev/null
    return
  fi
  old="$(_chrome_window_ids)"
  # -n: 이미 켜진 크롬에 '이 프로필로 새 창 하나' 를 전달 (옵션은 새 프로세스가 기존 크롬에 넘기고 끝남)
  open -na "Google Chrome" --args --profile-directory="$dir" --new-window about:blank >/dev/null 2>&1
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
    new="$(_chrome_window_ids | grep -vxF -f <(printf '%s\n' "$old" | sed '/^$/d' ; echo __none__) | head -1)"
    if [ -n "$new" ]; then echo "$new"; return; fi
    sleep 0.5
  done
  # 새 창을 못 찾으면 예전 방식으로
  osascript -e 'tell application "Google Chrome" to set w to make new window
tell application "Google Chrome" to return id of w' 2>/dev/null
}

# 이미 열려 있는 크롬 창을 그대로 쓴다 (새 창·새 프로필을 열지 않음). 로그인이 살아 있는 창에서만 콘솔이 동작하기 때문.
#   1) 콘솔 탭이 열린 창  2) 없으면 맨 앞 일반 창  3) 창이 하나도 없을 때만 새 창
#   → 창 크기·위치는 바꾸지 않고, 호출한 스크립트가 이 창을 닫지 않게(CHROME_REUSED=1) 쓰는 쪽에서 확인한다
chrome_reuse_window() {
  local w pid js
  js="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/chrome_pid.js"
  pid="${CHROME_PID:-$(chrome_main_pid)}"
  if [ -n "$pid" ]; then   # 프로세스 id 로 정확히 평소 크롬에 붙음 (다른 크롬이 떠 있어도 OK)
    w="$(CHROME_PID=$pid osascript -l JavaScript "$js" sawin 2>/dev/null)"
    [ -z "$w" ] && w="$(CHROME_PID=$pid osascript -l JavaScript "$js" frontwin 2>/dev/null)"
    [ -n "$w" ] && { echo "$w"; return; }
  fi
  _chrome_multi_check || return 0
  w="$(_chrome_sa_window)"
  [ -z "$w" ] && w="$(osascript -e 'tell application "Google Chrome" to if (count of windows) > 0 then return id of front window' 2>/dev/null)"
  if [ -n "$w" ]; then echo "$w"; return; fi
  chrome_new_window
}

# 새 창을 주 모니터(확장 모니터 말고)의 왼쪽 절반에 둔다. 전체 크기로 쓰려면 CHROME_WIN=full
chrome_new_window() {
  local w sw sh pid ref
  pid="${CHROME_PID:-$(chrome_main_pid)}"
  if [ -n "$pid" ] && [ "${CHROME_ALLOW_MULTI:-0}" != 1 ]; then
    # 프로세스 id 로 평소 크롬을 정확히 지정: 콘솔 탭이 있는 창을 앞으로 올린 뒤 새 창 → 같은 프로필(로그인 유지). 다른 용도의 크롬이 떠 있어도 무관
    export CHROME_PID="$pid"
    ref="$(CH sawin)"
    : > "$CHERR"
    w="$(CH newwin "$ref")"
    if [ -z "$w" ]; then echo "⚠ 평소 크롬(pid $pid)에 새 창 만들기 실패 (로그인 창=${ref:-없음}): $(tail -c 300 "$CHERR" 2>/dev/null)" >&2; fi
    if [ -n "$w" ]; then
      if [ "${CHROME_WIN:-half}" != full ]; then
        read -r sw sh < <(osascript -e 'tell application "Finder" to set b to bounds of window of desktop
return ((item 3 of b) as text) & " " & ((item 4 of b) as text)' 2>/dev/null)
        sw=${sw:-1440}; sh=${sh:-900}
        CH setbounds "$w" 0 25 $((sw/2)) "$sh" >/dev/null
      fi
      echo "$w"; return
    fi
  fi
  _chrome_multi_check || return 0
  w="$(_chrome_new_window_raw)"
  if [ -n "$w" ] && [ "${CHROME_WIN:-half}" != full ]; then
    read -r sw sh < <(osascript -e 'tell application "Finder" to set b to bounds of window of desktop
return ((item 3 of b) as text) & " " & ((item 4 of b) as text)' 2>/dev/null)
    sw=${sw:-1440}; sh=${sh:-900}
    osascript -e "tell application \"Google Chrome\" to set bounds of window id $w to {0, 25, $((sw/2)), $sh}" >/dev/null 2>&1
  fi
  echo "$w"
}


# ── 프로세스 id 방식 공용 함수 (스크립트들이 source 해서 씀). 창·탭 id 는 크롬이 준 값 그대로 ──
_CHJS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/chrome_pid.js"
CHERR="${TMPDIR:-/tmp}/chrome_ch.err"
CH() { CHROME_PID="${CHROME_PID:-$(chrome_main_pid)}" osascript -l JavaScript "$_CHJS" "$@" 2>>"$CHERR"; }
# W(작업 창 id) 를 쓰는 스크립트용 기본 함수: newtab <url> → 탭 id / tjs <탭id> <js>
chrome_pid_api() {
  newtab() { CH newtab "$W" "$1"; }
  tjs() { CH tjs "$W" "$1" "$2"; }
}
chrome_close_window() { CH closewin "$1" >/dev/null; }
chrome_set_bounds() { CH setbounds "$@" >/dev/null; }

# 직접 실행하면 시험: 어떤 프로필이 골라졌고 창이 열리는지
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "선택된 프로필 폴더: $(_chrome_profile_dir || true)  (비어 있으면 '맨 앞 프로필')"
  W="$(chrome_new_window)"; echo "새 창 id: ${W:-실패}"
  [ -n "$W" ] && osascript -e "tell application \"Google Chrome\" to close window id $W" >/dev/null 2>&1 && echo "(시험 창은 닫았습니다)"
fi
