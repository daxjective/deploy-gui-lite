#!/usr/bin/env python3
"""galaxy.py connect | setip <IP> | tcpip | readip | restart   — 갤럭시 무선 연결 

IP 는 설정의 GALAXY_IP_FILE 한 곳에만 저장 (환경변수·config.env 로 바꿀 수 있음).
실패하면 원인을 진단하고, 다음에 누를 GUI 버튼을 '@@next|액션키|설명' 줄로 알려 준다 (GUI 가 추천 버튼으로 바꿔 보여 줌).
"""
import os
import re
import subprocess
import sys
from pathlib import Path

IPFILE = Path(os.environ.get("GALAXY_IP_FILE") or Path.home() / ".android_test_ip")
IP_RE = re.compile(r"^\d{1,3}(\.\d{1,3}){3}$")


def run(cmd, timeout=30):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return p.returncode, (p.stdout + p.stderr).strip()
    except subprocess.TimeoutExpired:
        return 124, "시간 초과"
    except FileNotFoundError:
        return 127, f"{cmd[0]} 없음"


def get_ip():
    try:
        return IPFILE.read_text().strip()
    except OSError:
        return ""


def nxt(key, why):
    print(f"@@next|{key}|{why}")


def devices():
    """[(serial, state)]"""
    _, out = run(["adb", "devices"], 15)
    return [tuple(ln.split()[:2]) for ln in out.splitlines()[1:] if len(ln.split()) >= 2]


def state_of(target):
    return next((st for s, st in devices() if s == target), "")


def connect():
    ip = get_ip()
    if not ip:
        print("❌ 저장된 갤럭시 IP 가 없어요 (GALAXY_IP_FILE 이 비었음)")
        print("👉 폰 설정 → Wi-Fi ⚙ 에서 IP 를 보고 [갤럭시 IP 저장 + 연결] 을 누르세요")
        nxt("galaxy_ip", "폰의 IP 를 저장하고 연결")
        return 1
    target = f"{ip}:5555"
    print(f"📱 갤럭시 {target} 에 연결 중… (수 초~수십 초)")
    rc, out = run(["adb", "connect", target], 40)
    print(out)
    st = state_of(target)
    if st == "device":
        print("\n🟢 연결됐어요")
        for s, t in devices():
            print(f"   {s}\t{t}")
        return 0
    print(f"\n❌ 갤럭시 연결 실패 ({ip}) — 아래 순서대로 해 보세요")
    if st == "unauthorized":
        print("🔎 진단: 폰이 이 Mac 을 아직 허용 안 함 (unauthorized)")
        print("👉 📱 폰에 뜬 'USB 디버깅 허용' → 허용 → 다시 [갤럭시 무선 연결]")
        nxt("galaxy_connect", "폰에서 허용을 누른 뒤 다시 연결")
    elif st == "offline":
        print("🔎 진단: adb 가 폰을 offline 으로 봄 (연결이 반쯤 죽음)")
        run(["adb", "disconnect", target], 10)
        print(f"👉 adb disconnect {target} 를 해 뒀어요 → 다시 [갤럭시 무선 연결]  (그래도면 [adb 서버 다시 시작])")
        nxt("galaxy_connect", "끊었으니 다시 연결")
        nxt("galaxy_restart", "그래도 안 되면 adb 서버 다시 시작")
    else:
        ping = run(["ping", "-c1", "-t2", ip], 8)[0] == 0
        if not ping:
            print("🔎 진단: 폰이 이 IP 에서 응답 없음 (ping ❌) — 화면 꺼짐 / IP 바뀜 / 다른 Wi-Fi")
            print("👉 ① 📱 폰 화면 켜고 잠금 해제 (꺼지면 Wi-Fi 가 끊김) → 다시 [갤럭시 무선 연결]")
            print("👉 ② 그래도면 📱 폰 Wi-Fi ⚙ 에서 IP 확인 → 다르면 [갤럭시 IP 저장 + 연결]")
            print("👉 ③ Mac 이 같은 Wi-Fi 인지 (랜선도 뽑기):  ipconfig getifaddr en0")
            nxt("galaxy_connect", "폰 화면을 켜고 다시 연결")
            nxt("galaxy_ip", "IP 가 바뀌었으면 새 IP 저장 + 연결")
        elif run(["nc", "-z", "-G", "2", ip, "5555"], 8)[0] != 0:
            print("🔎 진단: 폰은 보이는데 5555 포트가 닫혀 있음 — 폰의 무선 모드가 풀림 (재부팅 후 흔함)")
            print("👉 🔌 케이블 꽂기 → [갤럭시 무선 모드 켜기] → 케이블 빼기 → 다시 [갤럭시 무선 연결]")
            nxt("galaxy_tcpip", "케이블을 꽂은 뒤 무선 모드 켜기")
        else:
            print("🔎 진단: 포트는 열려 있는데 adb 가 못 붙음 — 옛 adb 서버가 꼬임")
            print("👉 [adb 서버 다시 시작] → 다시 [갤럭시 무선 연결]")
            nxt("galaxy_restart", "adb 서버 다시 시작")
    return 1


def setip(ip):
    ip = (ip or "").strip()
    if not IP_RE.match(ip) or any(int(x) > 255 for x in ip.split(".")):
        print(f"❌ IP 형식이 아니에요: '{ip}'  (예: 192.168.68.134)")
        return 1
    IPFILE.write_text(ip + "\n")
    print(f"✅ 갤럭시 IP {ip} 를 {IPFILE} 에 저장 → 연결 시도")
    return connect()


def tcpip():
    usb = [s for s, st in devices() if ":" not in s and st == "device"]
    if not usb:
        print("❌ 케이블로 연결된 폰이 안 보여요 — 🔌 케이블을 꽂고 폰 화면의 'USB 디버깅 허용' 을 누른 뒤 다시")
        nxt("galaxy_tcpip", "케이블 꽂고 다시 시도")
        return 1
    rc, out = run(["adb", "-s", usb[0], "tcpip", "5555"], 20)
    print(out)
    if rc == 0:
        print("\n✅ 무선 모드를 켰어요. 👉 케이블을 빼고 [갤럭시 무선 연결]")
        nxt("galaxy_connect", "케이블을 뺀 뒤 무선 연결")
    return rc


def readip():
    usb = [s for s, st in devices() if ":" not in s and st == "device"]
    if not usb:
        print("❌ 케이블로 연결된 폰이 안 보여요 — 🔌 케이블을 꽂은 상태에서 눌러 주세요")
        return 1
    _, out = run(["adb", "-s", usb[0], "shell", "ip", "-f", "inet", "addr", "show", "wlan0"], 15)
    m = re.search(r"inet (\d+\.\d+\.\d+\.\d+)/", out)
    if not m:
        print("❌ 폰의 Wi-Fi IP 를 못 읽었어요 (폰이 Wi-Fi 에 연결돼 있나요?)")
        print(out)
        return 1
    print(f"📱 폰 Wi-Fi IP: {m.group(1)}")
    return setip(m.group(1))


def restart():
    rc1, o1 = run(["adb", "kill-server"], 15)
    rc2, o2 = run(["adb", "start-server"], 20)
    print((o1 + "\n" + o2).strip())
    if rc2 == 0:
        print("\n✅ adb 서버를 다시 켰어요")
        nxt("galaxy_connect", "다시 무선 연결")
    return rc2


if __name__ == "__main__":
    a = sys.argv[1:]
    cmd = a[0] if a else "connect"
    sys.exit({"connect": connect, "tcpip": tcpip, "readip": readip, "restart": restart}.get(cmd, lambda: setip(a[1] if len(a) > 1 else "") if cmd == "setip" else 2)())
