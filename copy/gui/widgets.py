"""작은 화면 부품: 눈에 띄는 스크롤바 · 툴팁 · 윈도우 탐색기식 글자 이동."""
import time
import tkinter as tk


class BigScroll(tk.Canvas):
    """macOS 기본 스크롤바는 가늘고 숨어서 잘 안 보임 → 항상 보이는 굵은 스크롤바 (드래그·트랙 클릭·휠)."""

    def __init__(self, parent, command, width=16):
        super().__init__(parent, width=width, height=1, highlightthickness=0, bg="#e5e7eb", cursor="arrow")
        self.command, self.lo, self.hi, self._off = command, 0.0, 1.0, 0.0
        self.bind("<Configure>", lambda e: self._draw())
        self.bind("<Button-1>", self._press)
        self.bind("<B1-Motion>", self._drag)
        self.bind("<Enter>", lambda e: self._draw(True))
        self.bind("<Leave>", lambda e: self._draw(False))

    def set(self, lo, hi):
        self.lo, self.hi = float(lo), float(hi)
        self._draw()

    def _geom(self):
        h = max(self.winfo_height(), 1)
        y0, y1 = self.lo * h, self.hi * h
        if y1 - y0 < 28:
            y1 = min(h, y0 + 28)
            y0 = y1 - 28
        return h, y0, y1

    def _draw(self, hover=False):
        self.delete("all")
        w = int(self["width"])
        h, y0, y1 = self._geom()
        full = self.hi - self.lo >= 0.999
        col = "#cbd5e1" if full else ("#374151" if hover else "#6b7280")
        self.create_rectangle(3, y0 + 1, w - 3, max(y1 - 1, y0 + 2), fill=col, outline=col)

    def _press(self, e):
        h, y0, y1 = self._geom()
        if y0 <= e.y <= y1:
            self._off = e.y - y0
        else:
            self.command("scroll", -1 if e.y < y0 else 1, "pages")

    def _drag(self, e):
        h, y0, y1 = self._geom()
        if self.hi - self.lo >= 0.999:
            return
        self.command("moveto", max(0.0, min(1.0, (e.y - self._off) / h)))


class Tooltip:
    """마우스를 올리면 잠시 뒤 설명이 뜬다."""

    def __init__(self, widget, text, delay=450):
        self.w, self.text, self.delay, self.tip, self.job = widget, text, delay, None, None
        widget.bind("<Enter>", self._enter, add="+")
        widget.bind("<Leave>", self._leave, add="+")
        widget.bind("<ButtonPress>", self._leave, add="+")

    def _enter(self, _e):
        self.job = self.w.after(self.delay, self._show)

    def _leave(self, _e=None):
        if self.job:
            self.w.after_cancel(self.job)
            self.job = None
        if self.tip:
            self.tip.destroy()
            self.tip = None

    def _show(self):
        if self.tip:
            return
        self.tip = tk.Toplevel(self.w)
        self.tip.wm_overrideredirect(True)
        x, y = self.w.winfo_rootx() + 8, self.w.winfo_rooty() + self.w.winfo_height() + 4
        self.tip.wm_geometry(f"+{x}+{y}")
        tk.Label(self.tip, text=self.text, justify="left", bg="#fffbe6", fg="#1f2937", relief="solid", borderwidth=1,
                 padx=8, pady=5, wraplength=420, font=("Helvetica", 12)).pack()


def typeahead(tree, columns, on_hit=None):
    """목록을 클릭하고 글자를 치면 그 글자로 시작하는(없으면 포함하는) 줄로 이동 — 윈도우 파일탐색기처럼. 1초 안에 친 글자는 이어서 검색."""
    st = {"buf": "", "t": 0.0}

    def on_key(e):
        ch = e.char
        if not ch or not ch.isprintable() or ch.isspace():
            return
        now = time.time()
        if now - st["t"] > 1.0:
            st["buf"] = ""
        st["t"] = now
        st["buf"] += ch.lower()
        q = st["buf"]
        rows = [(i, [str(tree.set(i, c)).lower() for c in columns]) for i in tree.get_children()]
        hit = next((i for i, v in rows if any(x.startswith(q) for x in v)), None) or next((i for i, v in rows if any(q in x for x in v)), None)
        if hit:
            tree.selection_set(hit)
            tree.focus(hit)
            tree.see(hit)
            if on_hit:
                on_hit(q)
    tree.bind("<Key>", on_key, add="+")


def paste_text(widget, root):
    """클립보드 글자를 커서 위치에 넣음 (고른 글자가 있으면 바꿈). Tk 클립보드가 비면 pbpaste 로 다시 읽음."""
    try:
        t = root.clipboard_get()
    except tk.TclError:
        t = ""
    if not t:
        try:
            import subprocess
            t = subprocess.run(["pbpaste"], capture_output=True, text=True, timeout=3).stdout
        except Exception:
            t = ""
    if not t:
        return
    if isinstance(widget, tk.Text):
        try:
            widget.delete("sel.first", "sel.last")
        except tk.TclError:
            pass
        widget.insert("insert", t)
    else:
        t = t.replace("\r", "").replace("\n", " ").strip()
        try:
            widget.delete("sel.first", "sel.last")
        except tk.TclError:
            pass
        widget.insert("insert", t)


def edit_keys(widget, root, readonly=False):
    """⌘C/⌘V/⌘X/⌘A 와 오른쪽 클릭 메뉴(복사·붙여넣기)를 확실히 붙인다. readonly 면 복사/전체 선택만."""
    ev = lambda name: (lambda e: (widget.event_generate(name), "break")[1])
    widget.bind("<Command-c>", ev("<<Copy>>"))
    if isinstance(widget, tk.Text):
        widget.bind("<Command-a>", lambda e: (widget.tag_add("sel", "1.0", "end-1c"), "break")[1])
    else:
        widget.bind("<Command-a>", lambda e: (widget.select_range(0, "end"), widget.icursor("end"), "break")[1])
    if not readonly:
        if widget.bind("<<Paste>>"):          # 이미 자기 붙여넣기 동작이 있는 칸(샵 검색)은 그대로 둠
            widget.bind("<Command-v>", ev("<<Paste>>"))
        else:
            for k in ("<Command-v>", "<Control-v>", "<<Paste>>", "<Shift-Insert>"):
                widget.bind(k, lambda e: (paste_text(widget, root), "break")[1])
        widget.bind("<Command-x>", ev("<<Cut>>"))
    menu = tk.Menu(widget, tearoff=0)
    menu.add_command(label="복사", command=lambda: widget.event_generate("<<Copy>>"))
    if not readonly:
        menu.add_command(label="붙여넣기", command=lambda: (widget.focus_set(), widget.event_generate("<<Paste>>") if widget.bind("<<Paste>>") else paste_text(widget, root)))
        menu.add_command(label="잘라내기", command=lambda: widget.event_generate("<<Cut>>"))
    menu.add_command(label="전체 선택", command=lambda: widget.event_generate("<Command-a>"))

    def pop(e):
        widget.focus_set()
        menu.tk_popup(e.x_root, e.y_root)
    for b in ("<Button-2>", "<Button-3>", "<Control-Button-1>"):
        widget.bind(b, pop)


def drag_select(tree, on_change=None):
    """Shift/⌘ 없이 마우스로 끌기만 해도 여러 줄이 선택됨. 한 줄 클릭은 그대로 한 줄 선택. 가장자리로 끌면 자동으로 스크롤."""
    st = {"anchor": None}

    def press(e):
        if e.state & 0x0005 or e.state & 0x0008 or e.state & 0x0010 or e.state & 0x0004:   # Shift/Control/Command(Mod1)/Option 이 눌려 있으면 기본 동작
            st["anchor"] = None
            return
        st["anchor"] = tree.identify_row(e.y) or None

    def motion(e):
        a = st["anchor"]
        if not a:
            return
        if e.y < 0:
            tree.yview_scroll(-1, "units")
        elif e.y > tree.winfo_height():
            tree.yview_scroll(1, "units")
        cur = tree.identify_row(max(0, min(e.y, tree.winfo_height() - 1)))
        if not cur:
            return
        kids = tree.get_children()
        try:
            i, j = sorted((kids.index(a), kids.index(cur)))
        except ValueError:
            return
        tree.selection_set(kids[i:j + 1])
        if on_change:
            on_change()
        return "break"
    tree.bind("<ButtonPress-1>", press, add="+")
    tree.bind("<B1-Motion>", motion, add="+")


class SelLabel(tk.Text):
    """라벨처럼 보이지만 마우스로 드래그해서 고르고 복사(⌘C·우클릭)할 수 있는 글자. 높이는 글 길이에 맞춰 자동."""

    def __init__(self, parent, text="", foreground="#000000", font=None, justify="left"):
        top = parent.winfo_toplevel()
        super().__init__(parent, width=1, height=1, wrap="word", relief="flat", bd=0, highlightthickness=0, padx=0, pady=0,
                         bg=top.cget("bg"), fg=foreground, font=font, cursor="xterm", takefocus=0, exportselection=False, state="disabled")
        self.bind("<Configure>", lambda e: self._fit())
        self.bind("<ButtonPress-1>", lambda e: self.focus_set(), add="+")
        edit_keys(self, top, readonly=True)
        self.configure(text=text)

    def configure(self, cnf=None, **kw):
        txt = kw.pop("text", None)
        kw.pop("wraplength", None)
        kw.pop("justify", None)
        kw.pop("anchor", None)
        if "foreground" in kw:
            kw["fg"] = kw.pop("foreground")
        if kw or cnf:
            super().configure(cnf, **kw)
        if txt is not None:
            super().configure(state="normal")
            self.delete("1.0", "end")
            self.insert("1.0", txt)
            super().configure(state="disabled")
            self._fit()

    config = configure

    def _fit(self):
        try:
            n = self.count("1.0", "end-1c", "displaylines")
            n = max(1, (n[0] if n else 1))
            if int(self.cget("height")) != n:
                super().configure(height=n)
        except tk.TclError:
            pass
