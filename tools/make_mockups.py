"""화면 시안 3종(HTML, 밝은/어두운 전환)을 mockups/ 에 만든다. 가짜 샵 데이터만 쓴다. 시안은 그림일 뿐 동작하지 않는다."""
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "mockups"
OUT.mkdir(exist_ok=True)

SHOPS = [  # id, 이름, 플랫폼, 상태, 사유
    ("greenbasket01", "초록바구니", "안드·iOS", "ok", ""),
    ("blueharbor02", "푸른항구", "안드·iOS", "fail", "iOS 서명 프로필에 이 맥의 인증서가 없음"),
    ("sunnyfarm03", "해맑은농장", "안드만", "ok", ""),
    ("mintmarket04", "민트마켓", "안드·iOS", "fail", "버전이 안 올라감 (기대 10.2+102)"),
    ("amberdeli05", "앰버델리", "안드·iOS", "fail", "아이콘에 투명 픽셀 3600개"),
    ("coralshop06", "코랄샵", "안드·iOS", "fail", "CSV iOS 버전 형식이 깨짐 + 스플래시 540px"),
    ("peachgarden08", "피치가든", "안드·iOS", "warn", "iOS 스토어 ID 가 비어 있음"),
]
ICON = {"ok": "✅", "warn": "⚠", "fail": "❌"}
LABEL = {"ok": "성공", "warn": "직접 확인", "fail": "실패"}

CSS = """
:root{--bg:#f6f7f9;--card:#fff;--ink:#1d2330;--mute:#6b7385;--line:#e3e6ec;--ok:#1b7f3b;--okbg:#e5f5ea;--warn:#8a5a00;--warnbg:#fff3d6;--fail:#b3261e;--failbg:#fde7e5;--accent:#2a5bd7;--accentbg:#e8eefc}
[data-theme=dark]{--bg:#12151c;--card:#1b2029;--ink:#e8ebf2;--mute:#97a0b3;--line:#2b3240;--ok:#6fd08c;--okbg:#17301f;--warn:#f0c46a;--warnbg:#3a2e14;--fail:#ff8f86;--failbg:#3d1d1b;--accent:#8fb0ff;--accentbg:#1d2a4a}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.5 -apple-system,"Apple SD Gothic Neo","Malgun Gothic",sans-serif}
header{display:flex;align-items:center;gap:12px;padding:14px 20px;border-bottom:1px solid var(--line);background:var(--card)}
header h1{font-size:17px;margin:0;flex:1}.badge{font-size:12px;padding:2px 8px;border-radius:99px;background:var(--accentbg);color:var(--accent)}
button{font:inherit;border:1px solid var(--line);background:var(--card);color:var(--ink);border-radius:8px;padding:6px 12px;cursor:pointer}
button.primary{background:var(--accent);border-color:var(--accent);color:#fff}
.chip{display:inline-block;font-size:13px;padding:1px 9px;border-radius:99px;white-space:nowrap}
.ok{color:var(--ok);background:var(--okbg)}.warn{color:var(--warn);background:var(--warnbg)}.fail{color:var(--fail);background:var(--failbg)}
.mute{color:var(--mute)}.card{background:var(--card);border:1px solid var(--line);border-radius:12px}
.note{padding:10px 20px;color:var(--mute);font-size:13px}
"""
JS = "<script>const b=document.getElementById('t');const m=matchMedia('(prefers-color-scheme: dark)');function s(d){document.documentElement.dataset.theme=d?'dark':'light';b.textContent=d?'☀ 밝게':'🌙 어둡게'}s(m.matches);b.onclick=()=>s(document.documentElement.dataset.theme!=='dark')</script>"


def page(title, body, extra_css=""):
    return f"""<!doctype html><html lang="ko"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title><style>{CSS}{extra_css}</style>
<header><h1>{title}</h1><span class="badge">시안 (가짜 데이터)</span><button id="t"></button></header>{body}{JS}</html>"""


def chip(st):
    return f'<span class="chip {st}">{ICON[st]} {LABEL[st]}</span>'


# 1) 표형
rows = "".join(f'<tr class="r"><td><input type="checkbox" {"checked" if st != "ok" else ""}></td><td><b>{i}</b><div class="mute">{n}</div></td><td class="mute">{p}</td><td>{chip(st)}</td><td class="mute">{why}</td></tr>' for i, n, p, st, why in SHOPS)
body1 = f"""<div class="wrap"><section class="card main"><div class="bar"><b>샵 7곳</b><span class="mute">· 이번 배치 · 보류 1곳은 숨김</span><span style="flex:1"></span><button>CSV 점검</button><button class="primary">▶ 검사 실행</button></div>
<table><tr class="h"><th></th><th>샵</th><th>배포</th><th>판정</th><th>사유</th></tr>{rows}</table></section>
<aside class="card side"><h3>다음 할 일</h3><p class="mute">검사 결과에서 자동으로 추천해요.</p>
<div class="todo"><span class="chip fail">❌ 3곳</span> 아이콘 투명 픽셀 → 흰 배경으로 합치기 <button>실행</button></div>
<div class="todo"><span class="chip fail">❌ 1곳</span> 버전을 올려서 다시 빌드 <button>실행</button></div>
<div class="todo"><span class="chip ok">✅ 3곳</span> 폰에 설치 <button class="primary">실행</button></div>
<h3>출력</h3><pre>▶ mintmarket04 (민트마켓)  기대 버전 안드 10.2+102
   ❌ FAIL 5개 (통과 3)
      - pubspec.yaml version: 실제[10.1.0+101]...</pre></aside></div>"""
css1 = ".wrap{display:grid;grid-template-columns:1fr 320px;gap:16px;padding:16px 20px}.bar{display:flex;gap:8px;align-items:center;padding:12px 14px;border-bottom:1px solid var(--line)}table{width:100%;border-collapse:collapse}th,td{padding:9px 14px;text-align:left;border-bottom:1px solid var(--line);vertical-align:top}th{color:var(--mute);font-weight:500;font-size:13px}.side{padding:14px}.side h3{margin:4px 0 6px;font-size:15px}.todo{display:flex;gap:6px;align-items:center;flex-wrap:wrap;padding:8px 0;border-bottom:1px solid var(--line);font-size:14px}pre{background:var(--bg);padding:10px;border-radius:8px;font-size:12px;overflow:auto;white-space:pre-wrap}"
(OUT / "01_표형.html").write_text(page("시안 1 · 표 한 장형", body1, css1), encoding="utf-8")

# 2) 단계형
steps = [("1 재료", "ok", "CSV 점검 · 받은 이미지 검사", "완료"), ("2 만들기", "ok", "프로젝트·이미지 교체·빌드", "완료"), ("3 검사", "fail", "프로젝트 값 검사", "3곳 실패"), ("4 폰 테스트", None, "안드 설치 · iOS 서명", "대기"), ("5 올리기", None, "Play · Archive", "대기")]
cards = "".join(f'<div class="card step {"cur" if st == "fail" else ""}"><div class="n">{n}</div><div>{chip(st) if st else "<span class=chip>· 대기</span>"}</div><div class="mute">{d}</div><div><b>{r}</b></div></div>' for n, st, d, r in steps)
fl = "".join(f'<div class="fail-row">{chip(st)} <b>{i}</b> <span class="mute">{why}</span> <button>고치기 안내</button></div>' for i, n, p, st, why in SHOPS if st != "ok")
body2 = f'<div class="flow">{cards}</div><section class="card" style="margin:0 20px 20px;padding:14px"><b>지금 막힌 곳: 3 검사</b><p class="mute">샵을 하나씩 열지 않고, 단계별로 막힌 샵만 모아 보여줘요.</p>{fl}<p><button class="primary">▶ 3 검사 다시 실행</button></p></section>'
css2 = ".flow{display:grid;grid-template-columns:repeat(5,1fr);gap:10px;padding:16px 20px}.step{padding:12px;display:flex;flex-direction:column;gap:6px}.step.cur{border:2px solid var(--accent)}.n{font-weight:700}.fail-row{display:flex;gap:8px;align-items:center;flex-wrap:wrap;padding:8px 0;border-top:1px solid var(--line)}"
(OUT / "02_단계형.html").write_text(page("시안 2 · 단계 흐름형", body2, css2), encoding="utf-8")

# 3) 카드형
cds = "".join(f'<div class="card shop {st}b"><div style="display:flex;justify-content:space-between"><b>{n}</b>{chip(st)}</div><div class="mute">{i} · {p}</div><div style="min-height:40px">{why or "문제 없음"}</div><div class="mini"><span>검사 {"✅" if st == "ok" else ("⚠" if st == "warn" else "❌")}</span><span>폰 ✅</span><span>올리기 ·</span></div></div>' for i, n, p, st, why in SHOPS)
body3 = f'<div class="note">샵을 카드로 훑어보는 화면. 카드를 누르면 오른쪽에서 출력과 다음 할 일이 열려요.</div><div class="grid">{cds}</div>'
css3 = ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(250px,1fr));gap:12px;padding:0 20px 20px}.shop{padding:14px;display:flex;flex-direction:column;gap:6px}.failb{border-left:5px solid var(--fail)}.warnb{border-left:5px solid var(--warn)}.okb{border-left:5px solid var(--ok)}.mini{display:flex;gap:10px;font-size:13px;color:var(--mute)}"
(OUT / "03_카드형.html").write_text(page("시안 3 · 샵 카드형", body3, css3), encoding="utf-8")

# 안내 페이지
idx = """<div style="max-width:820px;margin:0 auto;padding:20px"><p class="mute">번호를 골라 주세요. 고르기 전까지 실제 화면(창)은 만들지 않았어요. 시안마다 밝은/어두운 전환 버튼이 있어요.</p>
<div class="card" style="padding:14px;margin-bottom:12px"><h3>1번 표 한 장형 <span class="chip ok">추천</span></h3><p><a href="01_표형.html">열어 보기</a></p>
<p>장점: 지금 쓰는 GUI와 가장 비슷해 옮기기 쉽고, 샵이 많아도 한눈에 비교돼요. 오른쪽 '다음 할 일'로 판정에서 바로 실행까지 이어져요.<br>단점: 처음 보는 사람에게 "무엇부터 하지"를 알려주는 힘이 약해요.</p></div>
<div class="card" style="padding:14px;margin-bottom:12px"><h3>2번 단계 흐름형</h3><p><a href="02_단계형.html">열어 보기</a></p>
<p>장점: 재료→만들기→검사→폰→올리기 순서가 보여서 남이 써도 헤매지 않아요.<br>단점: 샵별로 비교하기는 불편하고, 단계가 바뀌면 화면 구조도 같이 바뀌어요.</p></div>
<div class="card" style="padding:14px"><h3>3번 샵 카드형</h3><p><a href="03_카드형.html">열어 보기</a></p>
<p>장점: 샵이 적을 때 보기 좋고 보기에 가장 부드러워요.<br>단점: 샵이 수십 개면 길어지고, 한 번에 여러 샵을 고르는 작업이 불편해요.</p></div>
<p><b>추천: 1번.</b> 작업 대부분이 "여러 샵을 골라 한 번에 돌리고 실패한 것만 본다"라서 표가 가장 빠르고, 2번의 단계 안내는 맨 위에 한 줄로 얹어 합칠 수 있어요.</p></div>"""
(OUT / "index.html").write_text(page("화면 시안 고르기", idx), encoding="utf-8")
print("시안 생성:", [p.name for p in sorted(OUT.glob('*.html'))])
