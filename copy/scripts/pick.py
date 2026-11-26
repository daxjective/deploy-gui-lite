#!/usr/bin/env python3
# pick.py <결과파일> 항목…  — 체크박스 고르기 (↑↓ 이동, 스페이스 선택/해제, 엔터 시작, a 전부, n 전부 해제, q 그만)
#   항목 형식 "값|보여줄 글자". 처음엔 전부 선택. 고른 값을 결과파일에 한 줄씩 씀 (q 면 빈 파일)
import curses, sys, locale, time
locale.setlocale(locale.LC_ALL, '')   # 한글 깨짐 방지
out, items = sys.argv[1], [a.split("|", 1) for a in sys.argv[2:]]
sel = [True] * len(items)
def ui(w):
    curses.curs_set(0); pos = 0
    time.sleep(0.3); curses.flushinp()   # 화면 열리기 전에 눌린 키(엔터 등)는 버림 → 실수로 바로 시작 안 됨
    t0 = time.time()
    while True:
        w.erase()
        w.addstr(0, 0, ">> 다시 돌릴 샵 고르기  (↑↓ 이동 · 스페이스 선택/해제 · 엔터 시작 · a 전부 · n 전부 해제 · q 그만)")
        for i, (v, label) in enumerate(items):
            line = f" {'▶' if i == pos else ' '} [{'x' if sel[i] else ' '}] {label}"
            try: w.addstr(i + 2, 0, line, curses.A_REVERSE if i == pos else 0)
            except curses.error: pass
        try: w.addstr(len(items) + 3, 0, f"   선택 {sum(sel)}개 / {len(items)}개")
        except curses.error: pass
        k = w.getch()
        if k in (curses.KEY_UP, ord('k')): pos = (pos - 1) % len(items)
        elif k in (curses.KEY_DOWN, ord('j')): pos = (pos + 1) % len(items)
        elif k == ord(' '): sel[pos] = not sel[pos]
        elif k == ord('a'): sel[:] = [True] * len(items)
        elif k == ord('n'): sel[:] = [False] * len(items)
        elif k in (10, 13, curses.KEY_ENTER) and time.time() - t0 > 0.7: return [v for (v, _), s in zip(items, sel) if s]
        elif k in (ord('q'), 27): return []
picked = curses.wrapper(ui)
open(out, "w").write("".join(p + "\n" for p in picked))
