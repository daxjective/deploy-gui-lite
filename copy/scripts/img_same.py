# 두 이미지가 "눈으로 보기에 같은지" 판단 (파일 바이트가 달라도 그림이 같으면 같음)
# 사용: python3 img_same.py A.png B.png  → "O" 또는 "X(차이값)"
import sys, subprocess, tempfile, os, struct
def px(path):
    out = tempfile.mktemp(suffix=".bmp")
    subprocess.run(["sips", "-s", "format", "bmp", "-z", "32", "32", path, "--out", out], capture_output=True)
    b = open(out, "rb").read(); os.remove(out)
    off = struct.unpack_from("<I", b, 10)[0]; bpp = struct.unpack_from("<H", b, 28)[0] // 8
    row = (32 * bpp + 3) & ~3
    return [b[off + y * row + x * bpp + c] for y in range(32) for x in range(32) for c in range(3)]
a, b = px(sys.argv[1]), px(sys.argv[2])
d = sum(abs(x - y) for x, y in zip(a, b)) / len(a)
print("O" if d < 6 else f"X({d:.0f})")
