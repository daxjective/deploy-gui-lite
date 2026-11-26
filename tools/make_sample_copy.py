"""정리한 복사본(copy/)용 가짜 샘플 데이터 만들기: python3 tools/make_sample_copy.py [출력폴더]   (기본 copy/sample)

기존 4파일 형식 그대로의 가짜 작업 폴더를 만든다. 샵 아이디, 앱 이름, 패키지, Firebase ID 는 전부 지어낸 것이다.
    sheets/최종_전체187행.csv   전체 샵 목록(판정 포함)       sheets/업로드_보류.csv   올리면 안 되는 샵
    sheets/shops.csv            샵별 빌드 입력 값(9칸)        sheets/배포_관리.xlsx    진행 관리 엑셀(계획 시트)
    batches/current.csv         이번 배치                    assets/<샵>/icon.png, splash.png
    template/apptemplate        가짜 템플릿 프로젝트          out/new_<샵>/<샵>        만들어진 가짜 샵 프로젝트
    logs/                       폰 설치·콘솔 기록 몇 줄
스크립트(verify_shops.sh 등)가 진짜로 읽고 검사할 수 있는 최소한의 파일만 담는다. 실제 Flutter 프로젝트는 아니다."""
import csv
import io
import json
import os
import struct
import sys
import time
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
from _parts import pngcheck, versions, xlsx  # noqa: E402

OUT = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "copy" / "sample"
PKG_PREFIX = "com.example"
LINK = "example.link"
TOKEN = "apptemplate"

# (shop_id, 앱 이름, 안드 버전, iOS 버전, iOS 스토어 ID, 판정, 배치, 보류, 메모)
SHOPS = [
    ("greenbasket01", "초록바구니", "10.0+100", "10.0+10.0", "id1000000001", "배포 가능", True, False, "정상"),
    ("blueharbor02", "푸른항구", "10.1+101", "10.1+10.1", "id1000000002", "배포 가능", True, False, "정상"),
    ("sunnyfarm03", "해맑은농장", "10.0+100", "", "", "배포 가능(안드만)", True, False, "안드만 배포 (iOS 없음)"),
    ("mintmarket04", "민트마켓", "10.1+101", "10.1+10.1", "id1000000004", "배포 가능", True, False, "버전을 아직 못 올린 샵 (검사에서 걸림)"),
    ("amberdeli05", "앰버델리", "10.0+100", "10.0+10.0", "id1000000005", "배포 가능", True, False, "아이콘에 투명 픽셀"),
    ("coralshop06", "코랄샵", "10.0+100", "10.0+10.0", "id1000000006", "배포 가능", True, False, "정상"),
    ("lilacmall07", "라일락몰", "9.9+99", "9.9+99", "id1000000007", "제외·보류", False, True, "보류 샵"),
    ("peachgarden08", "피치가든", "10.0+100", "10.0+10.0", "", "배포 가능", True, False, "iOS 스토어 ID 가 비어 있음"),
    ("tealgrocer09", "청록식료", "10.0+100", "10.0+10.0", "id1000000009", "배포 가능", True, False, "정상"),
    ("olivefarm10", "올리브팜", "10.1+101", "10.1+10.1", "id1000000010", "배포 가능", True, False, "정상 (콘솔 안드·iOS 모두 통과)"),
    ("plumbakery11", "자두베이커리", "10.0+100", "", "", "배포 가능(안드만)", True, False, "안드만 배포, 안드 콘솔 실패"),
    ("sandmarket12", "모래시장", "10.2+102", "10.2+10.2", "id1000000012", "배포 가능", True, False, "정상 (콘솔은 아직 안 돌림)"),
    ("pearlshop13", "진주상회", "10.0+100", "10.0+10.0", "id1000000013", "배포 가능", True, False, "iOS 콘솔 판정 줄 없음(직접 확인)"),
]
NOT_BUMPED = {"mintmarket04"}
ALPHA = {"amberdeli05"}
PALETTE = [(46, 125, 50), (21, 101, 192), (251, 192, 45), (0, 150, 136), (239, 108, 0), (194, 24, 91), (123, 31, 162), (255, 138, 101), (0, 121, 107), (85, 139, 47), (171, 71, 188), (2, 136, 209), (121, 85, 72)]
HEADER9 = ["shop_id", "package_name", "firebase_account", "firebase_project_id", "app_name", "ios_store_id", "android_version", "ios_version", "ios_bundle_id"]
HEADER20 = ["원본 행", "구분", "shop_id", "ig_존재여부", "시트색칠", "최종 판정", "판정 이유", "package_name", "app_name(최종)", "app_name(시트)",
            "안드 현재(Play)", "안드 상태", "iOS 현재(App Store)", "iOS 상태", "iOS 번들ID(다를 때)", "ios_store_id", "firebase_account",
            "firebase_project_id", "Play 링크", "App Store 링크"]


def w(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def fake_elf():
    """arm64 .so 흉내: ELF64 헤더 + 프로그램 헤더 1개(PT_LOAD, 정렬 16KB). 16KB 정렬 검사용."""
    b = bytearray(64 + 56)
    b[0:4] = b"\x7fELF"
    b[4] = 2
    struct.pack_into("<Q", b, 0x20, 64)
    struct.pack_into("<HH", b, 0x36, 56, 1)
    struct.pack_into("<I", b, 64, 1)
    struct.pack_into("<Q", b, 64 + 0x30, 16384)
    return bytes(b)


def project(P, sid, name, pkg, fbp, store, av, iv, color, icon_alpha=False, template=False):
    n, c = av.split("+")
    sv, bv = (iv.split("+") if iv else ("10.0", "10.0"))
    w(P / "pubspec.yaml", f"name: {sid}\nversion: {n}.0+{c}\n")
    w(P / "android/app/build.gradle", f'''android {{
    namespace = "{pkg}"
    defaultConfig {{
        applicationId = "{pkg}"
        minSdk = 24
        targetSdk = 36
        versionCode = {c}
        versionName = "{n}"
    }}
    signingConfigs {{
        release {{
            keyAlias = "release"
            storeFile file("release.jks")
        }}
    }}
}}
''')
    w(P / f"android/app/src/main/kotlin/{pkg.replace('.', '/')}/MainActivity.kt", f"package {pkg}\n\nclass MainActivity\n")
    w(P / "android/app/src/main/res/values/strings.xml",
      f'<resources>\n  <string name="app_name">{name}</string>\n  <string name="app_deeplink_scheme">{sid}</string>\n</resources>\n')
    w(P / "android/app/src/main/AndroidManifest.xml", f'''<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <application android:label="{name}">
    <intent-filter>
      <data android:scheme="https"/>
      <data android:scheme="{sid}"/>
      <data android:host="{sid}.{LINK}"/>
    </intent-filter>
  </application>
</manifest>
''')
    for f in ("main_activity.dart", "sub_activity.dart"):
        w(P / "lib/activities" / f, "const ua = 'Mozilla/5.0 (Linux; Android 15; wv)';\n")
    w(P / "lib/env/environ.dart", f'const SHOP_KEY = "{sid}";\nconst IOS_STORE_ID = "{store}";\n')
    fb = {"flutter": {"platforms": {"android": {"default": {"projectId": fbp}}, "ios": {"default": {"projectId": fbp}},
                                    "dart": {"lib/firebase_options.dart": {"projectId": fbp}}}}}
    w(P / "firebase.json", json.dumps(fb, indent=2))
    w(P / "android/app/google-services.json", json.dumps(
        {"project_info": {"project_id": fbp}, "client": [{"client_info": {"android_client_info": {"package_name": pkg}}}]}, indent=2))
    plist_head = '<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict>\n'
    w(P / "ios/Runner/Info.plist", plist_head + f'''<key>CFBundleShortVersionString</key><string>{sv}</string>
<key>CFBundleVersion</key><string>{bv}</string>
<key>CFBundleDisplayName</key><string>{name}</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>{sid}</string></array></dict></array>
</dict></plist>
''')
    w(P / "ios/Runner/GoogleService-Info.plist", plist_head + f"<key>BUNDLE_ID</key><string>{pkg}</string>\n<key>PROJECT_ID</key><string>{fbp}</string>\n</dict></plist>\n")
    w(P / "ios/Runner/Runner.entitlements", plist_head + f"<key>com.apple.developer.associated-domains</key><array><string>applinks:{sid}.{LINK}</string></array>\n</dict></plist>\n")
    w(P / "ios/Runner.xcodeproj/project.pbxproj",
      f"PRODUCT_BUNDLE_IDENTIFIER = {pkg};\nPRODUCT_BUNDLE_IDENTIFIER = {pkg}.RunnerTests;\n")
    for sub in ("assets/icon", "assets/splash", "ios/Runner/Assets.xcassets/AppIcon.appiconset", "android/app/src/main/res/mipmap-xxxhdpi"):
        (P / sub).mkdir(parents=True, exist_ok=True)
    pngcheck.write(P / "assets/icon/icon.png", 1024, 1024, color, hole=60 if icon_alpha else 0)
    pngcheck.write(P / "assets/splash/splash.png", 1125, 2436, color)
    pngcheck.write(P / "assets/splash/transparent.png", 16, 16, (255, 255, 255))
    gen = (min(color[0] + 7, 255), color[1], color[2])     # flutter_launcher_icons 가 만든 결과물 흉내 (템플릿과 달라야 함)
    pngcheck.write(P / "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png", 1024, 1024, gen)
    pngcheck.write(P / "android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png", 192, 192, gen)


def add_aab(P):
    d = P / "build/app/outputs/bundle/release"
    d.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(d / "app-release.aab", "w") as z:
        z.writestr("base/lib/arm64-v8a/libapp.so", fake_elf())
    os.utime(d / "app-release.aab", (time.time() + 5, time.time() + 5))   # 설정·이미지보다 새것


def main():
    if OUT.exists():
        import shutil
        shutil.rmtree(OUT)
    OUT.mkdir(parents=True)
    # 템플릿
    project(OUT / "template/apptemplate", TOKEN, "템플릿 앱", f"{PKG_PREFIX}.{TOKEN}", f"{TOKEN}-00000", "id0000000000", "10.0+100", "10.0+10.0", (120, 120, 120), template=True)
    # 샵별
    rows9, rows20, plan = [], [], []
    for i, (sid, name, av, iv, store, verdict, in_batch, hold, memo) in enumerate(SHOPS):
        pkg, fbp = f"{PKG_PREFIX}.{sid}", f"{sid}-00000"
        rows9.append([sid, pkg, "demo@example.com", fbp, name, store, av, iv, ""])
        rows20.append([str(i + 2), "수집", sid, "O", "", verdict, memo, pkg, name, name, av, "수집완료", iv, "수집완료" if iv else "", "", store,
                       "demo@example.com", fbp, f"https://play.google.com/console/u/0/developers/0/app/{4970000000000000000 + i}/app-dashboard",
                       f"https://appstoreconnect.apple.com/apps/{store[2:]}/distribution/info" if store else ""])
        plan.append([sid, name, "1", verdict, "", "", "", "", "O" if sid == "greenbasket01" else "", "O" if sid == "greenbasket01" else "", ""])
        if not in_batch:
            continue
        a = OUT / "assets" / sid
        a.mkdir(parents=True, exist_ok=True)
        pngcheck.write(a / "icon.png", 1024, 1024, PALETTE[i], hole=60 if sid in ALPHA else 0)
        pngcheck.write(a / "splash.png", 1125, 2436, PALETTE[i])
        built_av = av if sid in NOT_BUMPED else versions.exp_android(av)
        built_iv = iv if sid in NOT_BUMPED else (versions.exp_ios(iv) if iv else "")
        P = OUT / "out" / f"new_{sid}" / sid
        project(P, sid, name, pkg, fbp, store, built_av, built_iv, PALETTE[i], icon_alpha=sid in ALPHA)
        if sid in NOT_BUMPED:
            pass
        add_aab(P)
    def csvw(path, header, rows, bom=True):
        path.parent.mkdir(parents=True, exist_ok=True)
        buf = io.StringIO()
        cw = csv.writer(buf, lineterminator="\r\n")
        cw.writerow(header)
        cw.writerows(rows)
        path.write_text(buf.getvalue(), encoding="utf-8-sig" if bom else "utf-8")
    csvw(OUT / "sheets/shops.csv", HEADER9, rows9)
    csvw(OUT / "sheets/최종_전체187행.csv", HEADER20, rows20)
    csvw(OUT / "sheets/업로드_보류.csv", ["shop_id", "reason", "date"], [["lilacmall07", "가상 사유: 서비스 만료", "2026-01-01"]])
    csvw(OUT / "batches/current.csv", HEADER9, [r for r, s in zip(rows9, SHOPS) if s[6]], bom=False)   # 스크립트가 BOM 없는 파일을 기대함
    xlsx.write_xlsx(OUT / "sheets/배포_관리.xlsx", {
        "요약": [["배포 관리 요약 (샘플)"], ["입력은 '계획' 시트만 합니다."]],
        "계획": [["shop_id", "앱 이름", "일차", "판정", "아이디", "비번", "로그인 방식", "AAB(minSdk24)", "이미지 스왑", "폰 테스트(안드)", "폰 테스트(iOS)"]] + plan,
    })
    # 기록 몇 줄
    logs = OUT / "logs"
    w(logs / "phone_20260101-100000.txt",
      "greenbasket01 android example.demo 설치OK\nblueharbor02 android example.demo 설치OK\ngreenbasket01 ios example.demo 설치OK\n")
    for sid in ("greenbasket01", "blueharbor02"):
        w(logs / f"analytics_{sid}_android_20260101-100500.txt",
          f"I/flutter: 📊 Analytics event: app_open\nI/flutter: 📊 Analytics screen: /home\nI/flutter: 📊 Analytics screen: /goods\n# {sid} android PASS app_open=1 screen=2 fail=0\n")
    # 샵 목록의 상태 열(검사·안드 콘솔·iOS 콘솔)이 여러 경우를 보여 주도록 기록을 더 둔다
    #   greenbasket01: iOS 는 먼저 실패했다가 나중에 통과(가장 최근 기록이 이김), blueharbor02: iOS 실패, 안드만 샵은 iOS 생략,
    #   amberdeli05: 안드 기록은 있으나 판정 줄이 없음(직접 확인), coralshop06: 기록 없음
    w(logs / "analytics_sunnyfarm03_android_20260101-100600.txt",
      "I/flutter: 📊 Analytics event: app_open\n# sunnyfarm03 android PASS app_open=1 screen=1 fail=0\n")
    w(logs / "analytics_amberdeli05_android_20260101-100700.txt", "I/flutter: 📊 Analytics event: app_open\n(중간에 멈춤, 판정 줄 없음)\n")
    w(logs / "analytics_greenbasket01_ios_20260101-100800.txt", "# greenbasket01 ios FAIL app_open=0 screen=0 fail=0\n")
    w(logs / "analytics_greenbasket01_ios_20260101-102000.txt", "# greenbasket01 ios PASS app_open=1 screen=2 fail=0\n")
    w(logs / "analytics_blueharbor02_ios_20260101-100900.txt", "# blueharbor02 ios FAIL app_open=0 screen=0 fail=0\n")
    w(logs / "verify_20260101-090000.csv", "shop_id,결과,실패수,실패 항목\ngreenbasket01,FAIL,1,예전 검사 결과(더 최근 검사가 이김)\n")
    w(logs / "verify_20260101-101000.csv",
      "shop_id,결과,실패수,실패 항목\ngreenbasket01,PASS,0,\nblueharbor02,PASS,0,\nsunnyfarm03,PASS,0,\n"
      "mintmarket04,FAIL,5,build.gradle versionName: 실제[10.1] 기대[10.2]\namberdeli05,PASS,0,\npeachgarden08,FAIL,2,environ.dart IOS_STORE_ID: 실제[] 기대[id1000000008]\n"
      "tealgrocer09,PASS,0,\nolivefarm10,PASS,0,\nplumbakery11,PASS,0,\n")
    for sid in ("olivefarm10",):
        w(logs / f"analytics_{sid}_android_20260101-101100.txt", f"# {sid} android PASS app_open=1 screen=3 fail=0\n")
        w(logs / f"analytics_{sid}_ios_20260101-101200.txt", f"# {sid} ios PASS app_open=1 screen=2 fail=0\n")
    w(logs / "analytics_tealgrocer09_android_20260101-101300.txt", "# tealgrocer09 android PASS app_open=1 screen=2 fail=0\n")
    w(logs / "analytics_plumbakery11_android_20260101-101400.txt", "# plumbakery11 android FAIL app_open=0 screen=0 fail=0\n")
    w(logs / "analytics_pearlshop13_ios_20260101-101500.txt", "I/flutter: 📊 Analytics event: app_open\n(중간에 멈춤, 판정 줄 없음)\n")
    w(logs / "ios_uploads.csv", "shop_id,version,build,uploaded_at,archive\n")
    (OUT / "live_apps").mkdir(exist_ok=True)
    w(OUT / "live_apps/README.txt", "스토어에 이미 나가 있는 앱(ig_<샵>) 폴더를 두는 자리입니다. 비워 두면 기존 앱 대조는 건너뜁니다.\n")
    print(f"샘플 생성 완료: {OUT}  (샵 {len(SHOPS)}곳, 배치 {sum(1 for s in SHOPS if s[6])}곳)")


if __name__ == "__main__":
    main()
