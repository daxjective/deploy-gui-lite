"""표준 라이브러리만으로 만든 아주 작은 xlsx 읽기/쓰기 (openpyxl 설치 없이 동작). 읽기: read_xlsx(경로) -> {시트이름: [[칸,...],...]}"""
import re
import zipfile
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape

NS = {"m": "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
      "r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships"}
RELNS = "{http://schemas.openxmlformats.org/package/2006/relationships}"


def _col(n):
    s = ""
    n += 1
    while n:
        n, r = divmod(n - 1, 26)
        s = chr(65 + r) + s
    return s


def _colnum(ref):
    letters = re.match(r"[A-Z]+", ref).group(0)
    n = 0
    for ch in letters:
        n = n * 26 + ord(ch) - 64
    return n - 1


def write_xlsx(path, sheets):
    """sheets: {시트이름: [[칸,...], ...]}"""
    names = list(sheets)
    ct = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
          '<Default Extension="xml" ContentType="application/xml"/>',
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>']
    ct += [f'<Override PartName="/xl/worksheets/sheet{i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for i in range(len(names))]
    ct.append("</Types>")
    wb = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
          '<workbook xmlns="%s" xmlns:r="%s"><sheets>' % (NS["m"], NS["r"])]
    wb += [f'<sheet name="{escape(n)}" sheetId="{i + 1}" r:id="rId{i + 1}"/>' for i, n in enumerate(names)]
    wb.append("</sheets></workbook>")
    rels = ['<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">']
    rels += [f'<Relationship Id="rId{i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i + 1}.xml"/>' for i in range(len(names))]
    rels.append("</Relationships>")
    root = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("[Content_Types].xml", "".join(ct))
        z.writestr("_rels/.rels", root)
        z.writestr("xl/workbook.xml", "".join(wb))
        z.writestr("xl/_rels/workbook.xml.rels", "".join(rels))
        for i, n in enumerate(names):
            rows = []
            for r, row in enumerate(sheets[n]):
                cells = []
                for c, v in enumerate(row):
                    if v is None or v == "":
                        continue
                    cells.append(f'<c r="{_col(c)}{r + 1}" t="inlineStr"><is><t xml:space="preserve">{escape(str(v))}</t></is></c>')
                rows.append(f'<row r="{r + 1}">{"".join(cells)}</row>')
            z.writestr(f"xl/worksheets/sheet{i + 1}.xml",
                       '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
                       f'<worksheet xmlns="{NS["m"]}"><sheetData>{"".join(rows)}</sheetData></worksheet>')


def read_xlsx(path):
    """{시트이름: [[칸,...], ...]} (빈 칸은 '')"""
    out = {}
    with zipfile.ZipFile(path) as z:
        shared = []
        if "xl/sharedStrings.xml" in z.namelist():
            for si in ET.fromstring(z.read("xl/sharedStrings.xml")).findall("m:si", NS):
                shared.append("".join(t.text or "" for t in si.iter("{%s}t" % NS["m"])))
        rels = {r.get("Id"): r.get("Target") for r in ET.fromstring(z.read("xl/_rels/workbook.xml.rels")).iter(RELNS + "Relationship")}
        for sh in ET.fromstring(z.read("xl/workbook.xml")).find("m:sheets", NS):
            tgt = rels[sh.get("{%s}id" % NS["r"])].lstrip("/")
            part = tgt if tgt.startswith("xl/") else "xl/" + tgt
            rows = []
            for row in ET.fromstring(z.read(part)).iter("{%s}row" % NS["m"]):
                vals = {}
                for c in row.findall("m:c", NS):
                    t = c.get("t")
                    if t == "inlineStr":
                        v = "".join(x.text or "" for x in c.iter("{%s}t" % NS["m"]))
                    else:
                        ve = c.find("m:v", NS)
                        v = "" if ve is None or ve.text is None else ve.text
                        if t == "s" and v != "":
                            v = shared[int(v)]
                    vals[_colnum(c.get("r"))] = v
                if vals:
                    rows.append([vals.get(i, "") for i in range(max(vals) + 1)])
                else:
                    rows.append([])
            out[sh.get("name")] = rows
    return out
