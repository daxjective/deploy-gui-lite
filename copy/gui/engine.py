"""출력 해석(샵별 성패·사유) + 다음 행동 추천. 화면과 무관해서 단독으로 시험할 수 있다."""
import re

ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")
SEV = {"ok": 1, "warn": 2, "fail": 3}
ICON = {"ok": "✅", "warn": "⚠", "fail": "❌", None: "❔"}
LABEL = {"ok": "성공", "warn": "직접 확인", "fail": "실패", None: "판정 없음"}

# 한 줄이 요약/구분선이면 '지금 보고 있는 샵'을 잊는다 (요약 줄이 마지막 샵 것으로 오인되지 않게)
RESET = re.compile(r"요약|성공 \d+ ·|^[═─=\-]{3,}|다음에 할 일|^결과 파일")
FAIL = re.compile(r"❌|✗|\bFAIL\b|실패|error:|ERROR", re.I)
WARN = re.compile(r"⚠")
OK = re.compile(r"✅|\bPASS\b|설치OK|⏭")   # ⏭ = 이미 되어 있어 건너뜀(ios_profile 등) → 성공으로 본다
# ℹ 안내 줄 중 "…필요"로 끝나는 것은 사람이 해야 할 일(사람이 직접 해야 하는 단계) → 직접 확인으로 본다
INFO_TODO = re.compile(r"ℹ.*필요")
# 숫자 0 인 집계 문구("실패 0")는 실패가 아니다
ZERO_COUNT = re.compile(r"(실패|오류|FAIL|error)\s*[:=]?\s*0\b", re.I)
# analytics.sh 가 로그 보기를 멈출 때 셸이 찍는 작업 종료 안내("Terminated: 15 ( tail … grep -E "…|error:|…")). 안에 error: 글자가 있어도 실패가 아니다
JOB_NOISE = re.compile(r"Terminated: \d+|--line-buffered|\|\s*tee -a")
# analytics.sh 가 마지막에 남기는 확정 판정 줄: "# <샵> <os> PASS|FAIL"
VERDICT = re.compile(r"^#\s+(\S+)\s+(?:ios|android)\s+(PASS|FAIL)\b")


def clean(line):
    return ANSI.sub("", line).replace("\r", "").rstrip()


class Analyzer:
    """출력 줄을 한 줄씩 받아 샵별 {status, reason} 을 쌓는다. 판정이 없으면 status=None."""

    def __init__(self, shops):
        self.shops = list(shops)
        self.res = {s: {"status": None, "reason": ""} for s in self.shops}
        self.cur = None
        self._tail = 0   # 실패 줄 뒤에 붙는 "  - 항목" 줄을 사유에 덧붙일 남은 개수
        self._pat = {s: re.compile(r"(?<![\w.-])" + re.escape(s) + r"(?![\w-])") for s in self.shops}

    def _set(self, shop, sev, reason):
        r = self.res[shop]
        if SEV[sev] > SEV.get(r["status"], 0):
            r["status"], r["reason"] = sev, reason
        elif sev == r["status"] and not r["reason"]:
            r["reason"] = reason

    def feed(self, raw):
        line = clean(raw)
        if not line.strip():
            return
        if RESET.search(line) and not any(p.search(line) for p in self._pat.values()):
            self.cur = None
            self._tail = 0
            return
        # 실패 직후의 들여쓴 줄(verify 의 "   - 항목", phone.sh 의 "     Error (Xcode): …")은 사유에 붙인다
        if self._tail and self.cur and re.match(r"^\s{2,}\S", line) and not re.search(r"[✅❌⚠👉]", line):
            if len(self.res[self.cur]["reason"]) < 320:
                self.res[self.cur]["reason"] += " / " + line.strip().lstrip("- ").strip()[:150]
            self._tail -= 1
            return
        self._tail = 0
        if JOB_NOISE.search(line):
            return
        # analytics.sh 등이 샵 정보를 담아 그리는 상자(│ ┌ └) 안의 글자는 판정 대상이 아니다 ("비고: ⚠️ 확인 필요" 같은 시트 메모가 경고로 오인되던 문제)
        if line.lstrip()[:1] in ("│", "┌", "└", "├"):
            return
        v = VERDICT.match(line.strip())
        if v and v.group(1) in self.res:
            self.res[v.group(1)].update(status="ok" if v.group(2) == "PASS" else "fail", reason="" if v.group(2) == "PASS" else "analytics FAIL")
            self.cur = v.group(1)
            return

        mentioned = [s for s, p in self._pat.items() if p.search(line)]
        # 표 형식 한 줄: | ✅ | 앱 이름 | `shop_id` | 사유 |
        cells = [c.strip().strip("`") for c in line.strip().strip("|").split("|")] if line.lstrip().startswith("|") else []
        if mentioned:
            self.cur = mentioned[0] if len(mentioned) == 1 else self.cur
        targets = mentioned if mentioned else ([self.cur] if self.cur else [])
        if not targets:
            return

        text = ZERO_COUNT.sub("", line)
        if FAIL.search(text):
            sev = "fail"
        elif WARN.search(text) or INFO_TODO.search(text):
            sev = "warn"
        elif OK.search(text):
            sev = "ok"
        else:
            return
        reason = cells[3] if len(cells) >= 4 else re.sub(r"^[\s|✅❌⚠✗─=▶]+", "", line).strip()
        reason = re.sub(r"\s+", " ", reason)[:160]
        for s in targets:
            self._set(s, sev, reason if sev != "ok" else "")
        if sev == "fail" and len(targets) == 1:
            self._tail = 4

    def counts(self):
        c = {"ok": 0, "warn": 0, "fail": 0, None: 0}
        for r in self.res.values():
            c[r["status"]] += 1
        return c

    def ids(self, status):
        return [s for s, r in self.res.items() if r["status"] == status]


# 실패·경고 사유 → (설명, 이어서 할 액션 키 | "same" | None)
RULES = [
    (r"CSV 에서 .{0,12}못 찾음|App Store 링크를 못 찾음", "목록 csv(LIST_CSV)에 이 샵이 없거나 'App Store 링크' 칸이 비어 있어요 → 목록의 shop_id 와 링크 칸을 확인", None),
    (r"화면이 안 열림|로그인 확인", "콘솔에 로그인된 크롬이 필요해요 → 평소 쓰는 크롬에서 App Store Connect·Play 콘솔에 먼저 로그인한 뒤 다시 (프로필이 여러 개면 CHROME_PROFILE 로 지정)", "same"),
    (r"Apple 이벤트|크롬 창 생성 실패", "크롬 메뉴 '보기 > 개발자 > Apple 이벤트의 JavaScript 허용' 을 켜고, 터미널에 크롬 제어 권한을 준 뒤 다시", "same"),
    (r"iOS 스토어 ID 가 비어|iOS 건너뜀|iOS 없음", "iOS 가 없는 샵이거나 스토어 ID 칸이 비어 있어요 → 안드만 배포하는 샵이면 정상, 아니면 목록 csv 의 ios_store_id 를 채우기", None),
    (r"뒤에 '.*' 가 붙었|경로가 들어갔", "샵 아이디 오타예요 → 선택 목록에서 지우고 올바른 아이디로 다시 (명령이 한 줄에 이어 붙지 않았는지 확인)", None),
    (r"옛 템플릿", "옛 템플릿으로 만들어진 샵 → 최신 템플릿으로 새로 만들기 (이미 폰 테스트를 거친 샵은 빼고 진행)", "make_redo"),
    (r"Invalid large app icon|can't be transparent|alpha channel|투명 픽셀 있음", "아이콘에 투명 픽셀이 있어 Apple 이 거부해요 → 흰 배경으로 합쳐서 알파 제거 (원본은 백업됨)", "icon_alpha_fix"),
    (r"No space left|out of space|디스크가 꽉", "맥 디스크가 꽉 찼어요 → 서명 문제가 아닙니다. Xcode DerivedData·옛 Archives 를 정리해 여유를 만든 뒤 다시", None),
    (r"프로젝트 (폴더 )?없음|iOS 프로젝트 없음", "프로젝트가 아직 없음 → 템플릿으로 먼저 만들기", "make_redo"),
    (r"Provisioning|Push Notifications|서명 프로필|signing certificate", "iOS 서명 프로필이 없거나 이 맥의 인증서가 빠져 있음 → 프로필 만든 뒤 다시", "ios_profile"),
    (r"aab 없음|AAB.{0,6}없음|빌드 폴더 없음", "AAB 가 없음 → 이미지 교체 + 빌드부터", "swap_build"),
    (r"빌드번호 \d+ ≤|bad-version", "버전/빌드번호 문제 → 버전을 올려서 다시 빌드", "swap_bump"),
    (r"app_open·screen 이 다 안 찍", "앱이 뜨기 전에 끝냈을 가능성이 커요(엔터를 너무 일찍/여러 번 누름) → 다시 실행해서 콘솔에 'app_open' 이 찍힌 뒤에 엔터 한 번", "same"),
    (r"작업 폴더|NAS|Volumes|마운트|DATA_DIR", "작업 폴더 연결·설정 확인 (⚙ 설정의 DATA_DIR) 후 다시", "same"),
    (r"minSdk|지원 기기", "minSdk 24 로 올리고 AAB 재빌드", "minsdk24"),
    (r"설치 실패|안 잡힘|unavailable|연결", "폰 연결 확인 후 다시", "phone_check"),
]

# 성공했을 때 다음 단계: 액션 키 → [(설명, 다음 액션 키 | None)]
NEXT = {
    "icon_alpha_fix": [("고친 샵 Archive + 업로드", "archive_upload")],
    "ios_profile": [("프로필이 준비됐으니 폰에 설치", "phone_install")],
    "asset_unzip": [("이미지 교체 + AAB 빌드 (프로젝트가 최신 템플릿인지 먼저 확인했다면)", "swap_build"), ("이미지 교체 미리보기만", "swap_dry")],
    "make_redo": [("이미지가 도착했으면 zip 풀고 이미지 배치", "asset_unzip"), ("이미지가 이미 assets/ 에 있으면 바로 이미지 교체 + AAB 빌드", "swap_build")],
    "csv_make": [("프로젝트 만들기", "make_nobuild")],
    "make_nobuild": [("만든 프로젝트 검사", "verify")],
    "swap_dry": [("진짜 교체 + AAB 빌드", "swap_build")],
    "swap_build": [("만들어진 값 검사", "verify"), ("폰에 설치", "phone_install")],
    "swap_bump": [("폰에 설치", "phone_install")],
    "run_batch": [("검사 결과 확인 후 폰에 설치", "phone_install")],
    "verify": [("폰에 설치", "phone_install")],
    "phone_install": [("콘솔(Analytics) 확인", "analytics")],
    "analytics": [("안드로이드: Google Play Console 배포 도우미", "play_deploy"),
                  ("iOS: Archive + 업로드", "archive_upload")],
    "play_deploy": [("⛔ 콘솔에서 [검토를 위해 변경사항 제출] 은 직접 누르기", None)],
    "archive": [("업로드까지 하려면 Archive + 업로드", "archive_upload")],
    "archive_upload": [("TestFlight 처리 10~30분 기다린 뒤 iOS 배포 도우미", "ios_deploy")],
    "ios_deploy": [("⛔ 빌드 선택 후 [심사에 제출] 은 직접 누르기", None)],
    "minsdk24": [("폰에 설치", "phone_install")],
}


def suggest(action_key, analyzer, rc, stopped, rerun_ok=True):
    """[(설명, 액션 키 | None, 샵 목록)] — 화면에서 [실행]/[복사] 로 이어진다."""
    out = []
    bad = analyzer.ids("fail") + analyzer.ids("warn")
    left = analyzer.ids(None) if (stopped or rc not in (0, None)) else []
    used = set()

    for pat, why, nxt in RULES:
        hit = [s for s in bad if s not in used and re.search(pat, analyzer.res[s]["reason"])]
        if not hit:
            continue
        used.update(hit)
        keys = (nxt or "").split("|") if nxt and nxt.startswith("open:") else [action_key if nxt == "same" else nxt]
        for i, k in enumerate(keys):
            out.append((f"{why}  ({', '.join(hit)})" if i == 0 else "↳ 같이 열어서 값 비교", k, hit))

    rest = [s for s in bad if s not in used and analyzer.res[s]["status"] == "fail"]
    if rest and rerun_ok:
        out.append((f"실패한 샵만 다시 실행  ({', '.join(rest)})", action_key, rest))
    manual = [s for s in bad if s not in used and analyzer.res[s]["status"] == "warn"]
    if manual:
        out.append((f"⚠ 직접 확인 필요: 열려 있는 탭에서 확인  ({', '.join(manual)})", None, manual))
    if left and rerun_ok:
        why = "중지되어 판정이 없는 샵만 이어서 실행" if stopped else "판정이 안 난 샵 다시 실행 (출력 확인 필요)"
        out.append((f"{why}  ({', '.join(left)})", action_key, left))

    good = analyzer.ids("ok")
    if good and not stopped:
        for why, nxt in NEXT.get(action_key, []):
            out.append((f"{why}  ({', '.join(good)})", nxt, good))
    return out
