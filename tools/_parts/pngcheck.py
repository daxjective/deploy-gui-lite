"""PNG 규격 점검 (표준 라이브러리만). 크기·알파 채널·실제 투명 픽셀 수.
Apple 은 '알파 채널'이 아니라 투명/반투명 픽셀이 실제로 있을 때 아이콘을 거부한다."""
import struct
import zlib


def info(path):
    """{width,height,color_type,bit_depth,interlace, transparent_pixels(None=알 수 없음)}"""
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("PNG 가 아님")
    pos, ch, idat, trns = 8, {}, [], None
    while pos < len(data):
        ln, typ = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + ln]
        if typ == b"IHDR":
            ch["w"], ch["h"], ch["bd"], ch["ct"], _, _, ch["il"] = struct.unpack(">IIBBBBB", body)
        elif typ == b"IDAT":
            idat.append(body)
        elif typ == b"tRNS":
            trns = body
        pos += 12 + ln
    res = dict(width=ch["w"], height=ch["h"], color_type=ch["ct"], bit_depth=ch["bd"], interlace=ch["il"], transparent_pixels=0)
    ct, bd = ch["ct"], ch["bd"]
    has_alpha_ch = ct in (4, 6) or (ct == 3 and trns) or (ct in (0, 2) and trns)
    if not has_alpha_ch:
        return res
    if ch["il"] or bd != 8 or ct in (0, 2):
        res["transparent_pixels"] = None
        return res
    bpp = {4: 2, 6: 4, 3: 1}[ct]
    stride = ch["w"] * bpp
    raw = zlib.decompress(b"".join(idat))
    bad, prev, p = 0, bytearray(stride), 0
    for _ in range(ch["h"]):
        ft = raw[p]
        line = bytearray(raw[p + 1:p + 1 + stride])
        p += 1 + stride
        if ft == 1:
            for i in range(bpp, stride):
                line[i] = (line[i] + line[i - bpp]) & 255
        elif ft == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 255
        elif ft == 3:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                line[i] = (line[i] + ((a + prev[i]) >> 1)) & 255
        elif ft == 4:
            for i in range(stride):
                a = line[i - bpp] if i >= bpp else 0
                b = prev[i]
                c = prev[i - bpp] if i >= bpp else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[i] = (line[i] + pr) & 255
        if ct == 6:
            al = line[3::4]
            bad += len(al) - al.count(255)
        elif ct == 4:
            al = line[1::2]
            bad += len(al) - al.count(255)
        else:  # 팔레트 + tRNS
            t = list(trns) + [255] * (256 - len(trns))
            bad += sum(1 for v in line if t[v] < 255)
        prev = line
    res["transparent_pixels"] = bad
    return res


def write(path, w, h, color, hole=0, bands=None):
    """샘플 이미지 생성용. color=(r,g,b), 위쪽 절반은 조금 밝게. hole>0 이면 왼쪽 위 hole×hole 을 투명(RGBA)으로."""
    def chunk(t, b):
        c = struct.pack(">I", len(b)) + t + b
        return c + struct.pack(">I", zlib.crc32(t + b) & 0xFFFFFFFF)
    rgba = hole > 0
    px = 4 if rgba else 3
    r, g, b = color
    top = bytes([min(r + 40, 255), min(g + 40, 255), min(b + 40, 255)] + ([255] if rgba else [])) * w
    bot = bytes([r, g, b] + ([255] if rgba else [])) * w
    rows = []
    for y in range(h):
        row = bytearray(top if y < h // 2 else bot)
        if rgba and y < hole:
            for x in range(hole):
                row[x * 4:x * 4 + 4] = b"\x00\x00\x00\x00"
        rows.append(b"\x00" + bytes(row))
    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6 if rgba else 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(b"".join(rows), 6)) + chunk(b"IEND", b""))
