#!/usr/bin/env python3
"""배포 통합 GUI — 내가 만든 스크립트(_davin_v2/scripts · mobile-deploy-scripts)를 프로세스 순서로 한 화면에서 호출한다.

실행:  python3 mobile-deploy-scripts/gui/deploy_gui.py
원칙:  새 로직 없이 기존 스크립트 호출 + 출력 해석(성패·사유·다음 행동). 제출·게시·발송 버튼은 없다.
"""
import codecs
import csv
import json
import os
import queue
import re
import shlex
from pathlib import Path
import signal
import subprocess
import sys
import threading
import time
import tkinter as tk
from datetime import datetime
from tkinter import messagebox, ttk

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import actions as A          # noqa: E402
import engine as E           # noqa: E402
import help_text as H        # noqa: E402
import status as ST          # noqa: E402
import widgets as W          # noqa: E402

STATE = A.HERE / "state.json"
CHROME_LOCK = A.HERE / "logs" / "chrome.lock"   # 창이 여러 개일 때 크롬을 쓰는 작업은 한 번에 하나만
SUB = "--sub" in sys.argv                         # 보조 콘솔 창: 선택·북마크 저장 파일은 건드리지 않음
LOGDIR = A.HERE / "logs"

BG, FG = "#1e1e1e", "#d4d4d4"
TAGS = {"ok": "#4ec9b0", "fail": "#f48771", "warn": "#e5c07b", "cmd": "#61afef", "dim": "#808080", "head": "#c586c0"}


def login_path():
    """~/.zshrc 의 PATH(flutter·adb 등)를 GUI 에서도 쓰기 위해 로그인 셸에서 읽는다."""
    base = os.environ.get("PATH", "")
    try:
        out = subprocess.run(["zsh", "-ilc", 'printf "%s" "$PATH"'], capture_output=True, text=True, timeout=8).stdout
        got = out.strip().splitlines()[-1] if out.strip() else ""
    except Exception:
        got = ""
    extra = os.pathsep.join(["/opt/homebrew/bin", "/usr/local/bin", os.path.expanduser("~/.pub-cache/bin")])
    return ":".join(x for x in (got, base, extra) if x)


def load_all():
    """187행 전체: {shop_id: (판정, 앱 이름, 이유)} — 목록에 없는 아이디가 왜 안 되는지 알려주기 위함"""
    out = {}
    try:
        with open(A.LISTCSV, encoding="utf-8-sig", newline="") as f:
            for r in csv.DictReader(f):
                out[r["shop_id"]] = (r.get("최종 판정", ""), r.get("app_name(최종)") or r.get("app_name(시트)") or "", r.get("판정 이유", ""))
    except Exception:
        pass
    return out


def load_shops():
    """배포 가능한 샵만 (제외·보류 제외). 반환: [(shop_id, 앱 이름)]"""
    out = []
    try:
        with open(A.LISTCSV, encoding="utf-8-sig", newline="") as f:
            for r in csv.DictReader(f):
                if r.get("최종 판정", "").startswith("배포 가능"):
                    out.append((r["shop_id"], r.get("app_name(최종)") or r.get("app_name(시트)") or ""))
    except Exception as e:
        print("샵 목록을 못 읽음:", e, file=sys.stderr)
    # 앱 이름 가나다순 (한글 이름 먼저, 영문·숫자로 시작하는 이름은 뒤)
    out.sort(key=lambda x: (0 if x[1][:1] and "가" <= x[1][:1] <= "힣" else 1, x[1].lower(), x[0]))
    return out


class App:
    def __init__(self, root):
        self.root = root
        root.title("배포 도구 (정리판)" + (" · 보조 콘솔" if SUB else ""))
        root.geometry("1380x900")
        root.minsize(800, 700)
        self.shops = load_shops()
        self.names = dict(self.shops)
        self.allrows = load_all()
        self.status, self._sort = {}, None   # 샵 목록 상태 열(검사·안드 콘솔·iOS 콘솔), 열 머리글 정렬 상태 (열 키, 내림차순 여부)
        self._refresh_status()
        self.sel = []                      # 선택된 shop_id (순서 유지)
        self.undo, self.runsets, self._prev, self._need_input = [], [], None, False
        self.marks = []
        self._gx_next, self._usage, self.std_mode = [], None, tk.StringVar(value="order")
        self.actions = {a.key: a for a in A.get_actions()}
        self.q = queue.Queue()
        self.proc = None
        self.running = False
        self.stop_req = False
        self.env = dict(os.environ, PYTHONUNBUFFERED="1", TERM="dumb")
        self.os_var = tk.StringVar(value="")          # 비어 있음 = 아직 선택 안 함 (OS 가 필요한 버튼을 누르면 먼저 고르게 함)
        self.asset_var = tk.StringVar()
        self.date_var = tk.StringVar(value=datetime.now().strftime("%Y%m%d"))
        self.recs = []
        self._build_ui()
        self._load_state()
        self._render_sel()
        self._goto("시작")
        threading.Thread(target=self._init_env, daemon=True).start()
        self.root.after(60, self._poll)
        self.root.protocol("WM_DELETE_WINDOW", self._close)
        self._wheel_setup()

    # ── 화면 ──────────────────────────────────────────────
    def _build_ui(self):
        r = self.root
        ttk.Style().configure("Card.TButton", padding=(14, 6), font=("Helvetica", 13))
        top = ttk.Frame(r, padding=(8, 6))
        top.pack(fill="x")
        self.side_hidden = False
        self._has_lock = False
        self.btn_side = ttk.Button(top, text="☰", width=3, command=lambda: self._toggle_side())
        self.btn_side.pack(side="left", padx=(0, 10))
        W.Tooltip(self.btn_side, "왼쪽 샵 목록을 접거나 펴요 (⌘B).\n접으면 오른쪽 작업 화면이 넓어져요. 선택된 샵은 그대로예요.")
        self.root.bind("<Command-b>", lambda e: self._toggle_side())
        self.lbl_drive = ttk.Label(top, text="💾 확인 중")
        self.lbl_tools = ttk.Label(top, text="🛠 확인 중")
        self.lbl_drive.pack(side="left", padx=(0, 14))
        self.lbl_tools.pack(side="left")
        rb = ttk.Button(top, text="↻ 연결 다시 점검", command=lambda: threading.Thread(target=self._check_env, daemon=True).start())
        rb.pack(side="left", padx=10)
        W.Tooltip(rb, "작업 폴더·flutter·adb 가 지금 있는지 다시 확인해요.\n경로를 고쳤거나 드라이브를 늦게 연결했을 때 누르세요.")
        ttk.Button(top, text="?  도움말", command=lambda: self.show_help("시작")).pack(side="right", padx=(8, 0))
        rf = ttk.Button(top, text="📂 자료 모음", command=self.show_refs)
        rf.pack(side="right", padx=(8, 0))
        W.Tooltip(rf, "스크립트가 읽는 엑셀·csv·폴더를 한 곳에서 열어요.")
        sb_ = ttk.Button(top, text="⚙ 설정", command=self.show_settings)
        sb_.pack(side="right", padx=(8, 0))
        W.Tooltip(sb_, "작업 폴더와 각 파일·폴더 위치를 보고 고쳐요. 저장하면 config.env 에 기록되고 스크립트도 같은 값을 써요.")
        r.bind("<F1>", lambda e: self.show_help("시작"))
        if not SUB:
            nb = ttk.Button(top, text="🪟 새 콘솔 창", command=self.new_console)
            nb.pack(side="right", padx=(8, 0))
            W.Tooltip(nb, "독립된 콘솔 창을 하나 더 열어요. 창마다 따로 실행·중지돼요.\n보조 창은 선택 목록·북마크 저장 파일을 건드리지 않아요.")
        ttk.Label(top, text="⛔ 제출·게시·발송 없음", foreground="#b45309").pack(side="right")

        pan = ttk.PanedWindow(r, orient="horizontal")
        pan.pack(fill="both", expand=True, padx=8, pady=(0, 8))
        left = ttk.Frame(pan, padding=4)
        right = ttk.Frame(pan, padding=4)
        pan.add(left, weight=1)
        pan.add(right, weight=4)
        self._pan_w = 0
        self._pan, self._left = pan, left

        def fit_left(e):   # 창 너비가 바뀔 때 왼쪽 목록 폭을 30%(230~340px)로 맞춤 → 좁아져도 오른쪽이 밀리지 않음
            if e.width != self._pan_w:
                self._pan_w = e.width
                try:
                    pan.sashpos(0, min(520, max(400, int(e.width * 0.36))))
                except tk.TclError:
                    pass
        pan.bind("<Configure>", fit_left)

        # 왼쪽: 입력/검색 + 샵 목록
        ttk.Label(left, text="🔍 샵 검색 · 입력  (한글 이름도 됨, 여러 개는 공백·쉼표 + Enter)").pack(anchor="w")
        self.q_var = tk.StringVar()
        ent = ttk.Entry(left, textvariable=self.q_var)
        ent.pack(fill="x", pady=(2, 4))
        ent.bind("<Return>", self._enter_input)
        ent.bind("<<Paste>>", self._on_paste)
        W.edit_keys(ent, self.root)
        self.ent = ent
        r.bind("<Command-f>", lambda e: (ent.focus_set(), ent.select_range(0, "end")))
        self.q_var.trace_add("write", lambda *_: self._filter())
        # 하단(개수 문구·버튼)을 먼저 배치해야 목록이 공간을 다 먹지 않음
        bt = ttk.Frame(left)
        bt.pack(side="bottom", fill="x", pady=4)
        self.lbl_count = ttk.Label(left, text="", wraplength=260, justify="left")
        self.lbl_count.pack(side="bottom", anchor="w")
        self.lbl_pick = ttk.Label(left, text="", foreground="#1d4ed8", font=("Helvetica", 12, "bold"))
        self.lbl_pick.pack(side="bottom", anchor="w")
        tf = ttk.Frame(left)
        tf.pack(fill="both", expand=True)
        self.tree = ttk.Treeview(tf, columns=("id", "name", "chk", "and", "ios"), show="headings", selectmode="extended", height=10)
        for c, t_, w_, anc in (("id", "shop_id", 110, "w"), ("name", "앱 이름", 100, "w"), ("chk", "검사", 44, "center"), ("and", "안드", 44, "center"), ("ios", "iOS", 52, "center")):
            self.tree.heading(c, text=t_, command=lambda c=c: self._sort_by(c))
            self.tree.column(c, width=w_, minwidth=40, anchor=anc, stretch=c in ("id", "name"))
        sb = W.BigScroll(tf, self.tree.yview)
        self.tree.configure(yscrollcommand=sb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        sb.pack(side="left", fill="y")
        W.typeahead(self.tree, ("id", "name"))
        W.drag_select(self.tree)
        self.tree.bind("<<TreeviewSelect>>", lambda e: self._pick_count(), add="+")
        W.Tooltip(self.tree, "목록을 한 번 클릭한 뒤 영문을 치면 그 아이디로 이동해요 (윈도우 탐색기처럼).\n한글 이름은 위 검색칸에 치면 바로 걸러져요.\n더블클릭하면 선택에 추가돼요.")
        self.tree.bind("<Double-1>", lambda e: self._add_from_tree())
        b_add = ttk.Button(bt, text="선택에 추가 ▶", command=self._add_from_tree)
        b_add.pack(side="left")
        b_all = ttk.Button(bt, text="보이는 것 전부 ▶", command=lambda: self._add_ids([self.tree.set(i, "id") for i in self.tree.get_children()]))
        b_all.pack(side="left", padx=4)
        b_st = ttk.Button(bt, text="↻ 상태", width=7, command=lambda: (self._refresh_status(), self._filter()))
        b_st.pack(side="left")
        W.Tooltip(b_st, "검사·안드 콘솔·iOS 콘솔 칸을 기록 파일에서 다시 읽어요.\n✅ 통과  ❌ 실패  ⚠ 직접 확인  - 기록 없음  생략 = 안드만 배포 샵의 iOS\n작업이 끝날 때마다 저절로 갱신돼요. 칸 머리글을 누르면 그 칸 기준으로 정렬돼요(실패가 위로).")
        W.Tooltip(b_add, "위 목록에서 고른 샵(여러 개 선택 가능: ⌘/Shift 클릭)을 선택 목록에 넣어요.")
        W.Tooltip(b_all, "검색으로 걸러진 샵을 전부 선택 목록에 넣어요.")
        self._filter()

        # 오른쪽: 위(샵 선택 + 할 일) / 아래(콘솔) — 사이 경계를 끌어서 크기를 조절할 수 있음
        right.columnconfigure(0, weight=1)
        right.rowconfigure(0, weight=1)
        # 오른쪽 전체를 세로 스크롤 영역에 넣고, 위(할 일)와 콘솔 사이의 손잡이를 끌어 콘솔 높이를 조절한다.
        # 콘솔을 키워서 전체가 창보다 커지면 오른쪽 스크롤바로 내려 볼 수 있음.
        oc = tk.Canvas(right, highlightthickness=0, height=1)
        osb = W.BigScroll(right, oc.yview)
        oc.configure(yscrollcommand=osb.set)
        osb.grid(row=0, column=1, sticky="ns")
        oc.grid(row=0, column=0, sticky="nsew")
        right.columnconfigure(1, weight=0)
        vp = ttk.Frame(oc)
        self._oc_win = oc.create_window((0, 0), window=vp, anchor="nw")
        topf, botf = ttk.Frame(vp), ttk.Frame(vp)
        vp.columnconfigure(0, weight=1)
        vp.rowconfigure(0, weight=1)
        topf.grid(row=0, column=0, sticky="nsew")
        grip = tk.Frame(vp, bg="#d1d5db", height=6, cursor="sb_v_double_arrow")
        grip.grid(row=1, column=0, sticky="ew", pady=4)
        botf.grid(row=2, column=0, sticky="nsew")
        self._con_h, self._oc_h, self._top_min = 400, 0, 600   # 각 영역은 넉넉히 잡고, 모자라면 전체를 스크롤
        W.Tooltip(grip, "끌어서 콘솔 높이를 바꿔요. 전체가 창보다 커지면 오른쪽 스크롤바로 내려 볼 수 있어요.")

        def relayout():
            if not self._oc_h:
                return
            self.cbox.configure(height=self._con_h)
            vp.update_idletasks()
            H = max(self._oc_h, self._top_min + botf.winfo_reqheight() + 14)
            oc.itemconfigure(self._oc_win, height=H, width=max(oc.winfo_width(), 1))
            oc.configure(scrollregion=(0, 0, oc.winfo_width(), H))

        def on_oc(e):
            self._oc_h = e.height
            relayout()
        oc.bind("<Configure>", on_oc)
        self._drag = None

        def g_press(e):
            self._drag = (e.y_root, self._con_h)

        def g_move(e):
            if self._drag:
                self._con_h = max(200, self._drag[1] - (e.y_root - self._drag[0]))
                relayout()
        grip.bind("<ButtonPress-1>", g_press)
        grip.bind("<B1-Motion>", g_move)
        self._oc = oc
        oc.configure(yscrollincrement=14)
        topf.columnconfigure(0, weight=1)
        topf.rowconfigure(1, weight=1)
        botf.columnconfigure(0, weight=1)
        botf.rowconfigure(0, weight=1)

        selbox = ttk.LabelFrame(topf, text="선택된 샵  (모든 단계가 이 목록으로 실행)", padding=4)
        selbox.grid(row=0, column=0, sticky="ew")
        head = ttk.Frame(selbox)
        head.pack(fill="x", pady=(0, 4))
        b1 = ttk.Button(head, text="모두 비우기", command=self._clear_sel)
        b2 = ttk.Button(head, text="삭제", command=self._remove_sel)
        b3 = ttk.Button(head, text="📋 붙여넣기", command=self._paste_add)
        b5 = ttk.Button(head, text="📋 복사", command=lambda: self._copy_sel(True))
        W.Tooltip(b5, "표에서 고른 샵(없으면 전체)의 아이디를 한 줄에 하나씩 복사해요. ⌘C 도 같아요.")
        b4 = ttk.Button(head, text="↩ 되돌리기", command=self._undo_sel)
        W.Tooltip(b4, "선택 목록을 바꾸기 직전 상태로 되돌려요 (삭제·비우기·붙여넣기를 잘못 했을 때). 여러 번 누르면 더 이전으로 가요.")
        b6 = ttk.Button(head, text="🔖 북마크", command=self.show_marks)
        W.Tooltip(b6, "자주 같이 쓰는 샵 묶음을 이름·메모와 함께 저장해 두고 불러와요.\n예: '10/28 푸시 테스트 3개 — 데모샵 일이랑 같이'")
        for b_ in (b6, b1, b2, b3, b4, b5):
            b_.pack(side="right", padx=(4, 0))
        W.Tooltip(b3, "복사해 둔 샵 아이디(줄바꿈·공백·쉼표로 구분, 엑셀 열 복사도 OK)를 한 번에 아래 목록에 넣어요.\n입력칸에서 ⌘V 해도 똑같아요.\n앱 이름(예: 데모샵 일)이어도 하나로 정해지면 찾아서 넣고, 못 찾은 건 검색칸에 넣어 드려요.")
        W.Tooltip(b2, "아래 표에서 고른 샵을 '선택 목록'에서만 지워요.\n샵 자체나 파일은 지워지지 않아요. (표에서 고르고 Delete 키도 돼요)")
        W.Tooltip(b1, "선택된 샵을 전부 목록에서 지워요. (샵 자체는 그대로)")
        self.os_btns = []
        self.os_var.trace_add("write", lambda *_: (self._paint_os(), self._update_hint()))
        self.lbl_sel = ttk.Label(head, text="")
        self.lbl_sel.pack(side="left")
        sf = ttk.Frame(selbox)
        sf.pack(fill="x")
        self.sel_tree = ttk.Treeview(sf, columns=("id", "name", "note"), show="headings", height=3, selectmode="extended")
        for c, t, w, st in (("id", "shop_id", 150, False), ("name", "앱 이름", 190, False), ("note", "", 40, True)):
            self.sel_tree.heading(c, text=t)
            self.sel_tree.column(c, width=w, minwidth=40, stretch=st)
        ss = W.BigScroll(sf, self.sel_tree.yview)
        self.sel_tree.configure(yscrollcommand=ss.set)
        self.sel_tree.pack(side="left", fill="x", expand=True)
        ss.pack(side="left", fill="y")
        W.typeahead(self.sel_tree, ("id", "name"))
        W.drag_select(self.sel_tree, self._pick_count)
        self.sel_tree.bind("<<TreeviewSelect>>", lambda e: self._pick_count(), add="+")
        self.sel_tree.bind("<Command-c>", lambda e: self._copy_sel(True))
        self.sel_tree.bind("<Command-a>", lambda e: (self.sel_tree.selection_set(self.sel_tree.get_children()), "break")[1])
        sm = tk.Menu(self.sel_tree, tearoff=0)
        sm.add_command(label="고른 샵 복사 (없으면 전체)", command=lambda: self._copy_sel(True))
        sm.add_command(label="전체 복사", command=lambda: self._copy_sel(False))
        sm.add_command(label="고른 샵 삭제", command=self._remove_sel)
        for b in ("<Button-2>", "<Button-3>", "<Control-Button-1>"):
            self.sel_tree.bind(b, lambda e: (self.sel_tree.focus_set(), sm.tk_popup(e.x_root, e.y_root)))
        for key in ("<Delete>", "<BackSpace>"):
            self.sel_tree.bind(key, lambda e: self._remove_sel())

        self.detail = tk.StringVar()
        stepbox = ttk.LabelFrame(topf, text="🧰 작업 버튼", padding=8)
        stepbox.grid(row=1, column=0, sticky="nsew", pady=(6, 0))
        self.lbl_hint = W.SelLabel(stepbox, font=("Helvetica", 13, "bold"))
        self.lbl_hint.pack(fill="x")
        nav = ttk.Frame(stepbox)
        nav.pack(fill="x", pady=6)
        qb = ttk.Button(nav, text="?", width=3, command=lambda: self.show_help(self.step))
        qb.pack(side="right")
        self.btn_stepref = ttk.Button(nav, text="📂", width=3, command=lambda: self._ref_popup(A.STEP_REFS[self.step], A.STEP_LABEL[self.step]))
        self.btn_stepref.pack(side="right", padx=2)
        W.Tooltip(self.btn_stepref, "이 단계에서 참고하는 파일·폴더 보기 (눌러서 열기)")
        W.Tooltip(qb, "이 단계가 뭘 하는지, 어떻게 쓰는지 설명을 열어요.")
        ttk.Button(nav, text="▶", width=3, command=lambda: self._step_move(1)).pack(side="right", padx=2)
        self.step_var = tk.StringVar()
        self.cmb = ttk.Combobox(nav, textvariable=self.step_var, state="readonly", values=[A.STEP_LABEL[x] for x in A.STEPS])
        self.cmb.pack(side="right", fill="x", expand=True, padx=2)
        ttk.Button(nav, text="◀", width=3, command=lambda: self._step_move(-1)).pack(side="right", padx=2)
        self.cmb.bind("<<ComboboxSelected>>", lambda e: self._goto([k for k, v in A.STEP_LABEL.items() if v == self.step_var.get()][0]))
        self.lbl_step = W.SelLabel(stepbox, foreground="#4b5563", font=("Helvetica", 12))
        self.lbl_step.pack(fill="x")
        host = ttk.Frame(stepbox)
        host.pack(fill="both", expand=True, pady=(6, 0))
        self.cv = tk.Canvas(host, highlightthickness=0, height=120)
        vs = W.BigScroll(host, self.cv.yview)
        self.cv.configure(yscrollcommand=vs.set)
        vs.pack(side="right", fill="y")
        self.cv.pack(side="left", fill="both", expand=True)
        self.page = ttk.Frame(self.cv, padding=(2, 2, 10, 2))
        self.page_win = self.cv.create_window((0, 0), window=self.page, anchor="nw")
        self._wrap = []
        self.cv.bind("<Configure>", self._on_cv)
        self.page.bind("<Configure>", lambda e: self.cv.configure(scrollregion=self.cv.bbox("all")))
        self.cv.configure(yscrollincrement=14)
        self.step, self.scn = "시작", 0
        self.scn_var = tk.IntVar(value=0)


        # 콘솔
        cbox = ttk.LabelFrame(botf, text="🖥 콘솔", padding=4, height=400)
        cbox.grid(row=0, column=0, sticky="nsew")
        cbox.pack_propagate(False)
        self.cbox = cbox
        tool = ttk.Frame(cbox)
        tool.pack(fill="x")
        self.btn_stop = tk.Button(tool, text="⏹ 중지", command=self.stop, state="disabled", fg="#b91c1c")
        self.btn_stop.pack(side="left")
        W.Tooltip(self.btn_stop, "지금 도는 작업을 (자식 프로세스까지) 멈춰요.")
        self.lbl_run = ttk.Label(tool, text="⚪ 실행 중인 작업 없음")
        self.lbl_run.pack(side="right")
        self.pbar = ttk.Progressbar(tool, mode="indeterminate", length=90)   # 실행 중에만 보임 (끝나면 숨김)
        self._spin_i = 0
        self.con = tk.Text(cbox, bg=BG, fg=FG, insertbackground=FG, font=("Menlo", 12), wrap="word", height=5, undo=False, exportselection=False)
        csb = W.BigScroll(cbox, self.con.yview)
        self.con.configure(yscrollcommand=csb.set)
        csb.pack(side="right", fill="y")
        self.con.pack(fill="both", expand=True)
        W.edit_keys(self.con, self.root, readonly=True)
        self.con.bind("<ButtonRelease-1>", lambda e: self.root.after(30, self._auto_copy), add="+")   # 드래그해서 고르면 바로 복사
        eb = ttk.Button(tool, text="⬇ 맨 끝으로", command=self._to_end)
        eb.pack(side="left", padx=6)
        W.Tooltip(eb, "콘솔을 맨 끝 줄로, 화면 전체도 맨 아래로 내려요. (작업이 끝나면 자동으로도 해요)")
        self.term_var = tk.BooleanVar(value=False)
        mb = ttk.Menubutton(tool, text="⋯ 더보기 ▾")
        mb.pack(side="left")
        mm = tk.Menu(mb, tearoff=0)
        mb["menu"] = mm
        mm.add_command(label="📋 복사 (고른 글자, 없으면 전체)", command=self._copy_console)
        mm.add_command(label="🗑 콘솔 지우기", command=lambda: self.con.delete("1.0", "end"))
        mm.add_command(label="📁 로그 폴더 열기", command=lambda: subprocess.Popen(["open", str(LOGDIR)]))
        mm.add_separator()
        mm.add_checkbutton(label="🖥 새 터미널 창에서 실행 (입력도 그 창에서)", variable=self.term_var)
        W.Tooltip(mb, "복사 · 지우기 · 로그 폴더 · 터미널 창 실행 모드")
        for k, v in TAGS.items():
            self.con.tag_configure(k, foreground=v)
        self.con.tag_configure("bold", font=("Menlo", 12, "bold"))

        inp = ttk.Frame(botf)
        inp.grid(row=1, column=0, sticky="ew", pady=(4, 0))
        pb = ttk.Button(inp, text="📋 붙여넣기", width=10, command=lambda: (self.in_entry.focus_set(), W.paste_text(self.in_entry, self.root)))
        pb.pack(side="right", padx=1)
        for t, v in reversed((("보내기", None), ("✅ y (예)", "y"), ("❌ n (아니오)", "n"), ("↵ Enter", ""))):
            ttk.Button(inp, text=t, width=11 if v is not None else 7, command=lambda v=v: self._send(self.in_var.get() if v is None else v)).pack(side="right", padx=1)
        ttk.Label(inp, text="⌨ 입력줄").pack(side="left")
        W.Tooltip(inp, "실행 중: y / n / 엔터 같은 답을 그 작업에 보내요.\n실행 중이 아닐 때: 쓴 글자를 명령어로 보고 확인창 뒤에 여기서 바로 실행해요 (삭제·sudo·git push 는 막아 둠).")
        self.in_var = tk.StringVar()
        e2 = ttk.Entry(inp, textvariable=self.in_var, width=10)
        e2.pack(side="left", fill="x", expand=True, padx=6)
        e2.bind("<Return>", lambda e: self._send(self.in_var.get()))
        W.edit_keys(e2, self.root)
        self.in_entry = e2

        self.rec_box = ttk.LabelFrame(botf, text="▶ 다음 행동 추천  (자동 실행 안 함 — [실행] 은 확인창을 거침)", padding=4)
        self.rec_box.grid(row=2, column=0, sticky="ew", pady=(6, 0))
        rc = ttk.Frame(self.rec_box)
        rc.pack(fill="x")
        self.rec_cv = tk.Canvas(rc, highlightthickness=0, height=84)
        rs = W.BigScroll(rc, self.rec_cv.yview)
        self.rec_cv.configure(yscrollcommand=rs.set)
        rs.pack(side="right", fill="y")
        self.rec_cv.pack(side="left", fill="x", expand=True)
        self.rec_inner = ttk.Frame(self.rec_cv)
        self._rec_win = self.rec_cv.create_window((0, 0), window=self.rec_inner, anchor="nw")
        self.rec_cv.bind("<Configure>", lambda e: self.rec_cv.itemconfigure(self._rec_win, width=e.width))
        self.rec_inner.bind("<Configure>", lambda e: self.rec_cv.configure(scrollregion=self.rec_cv.bbox("all")))
        ttk.Label(self.rec_inner, text="실행이 끝나면 여기에 추천이 나옵니다.", foreground="#6b7280").pack(anchor="w")

    # ── 참고 자료 바로가기 ─────────────────────────────────
    def _open_ref(self, k, reveal=False):
        name, path, _note = A.REFS[k]
        if not path.exists():
            messagebox.showwarning("파일 없음", f"{name}\n{path}\n\n경로에 없습니다 (⚙ 설정의 경로 확인).")
            return
        subprocess.Popen(["open", "-R", str(path)] if reveal else ["open", str(path)])

    def _ref_links(self, parent, keys, small=True):
        """파란 글씨 = 클릭하면 열기, 📁 = Finder 에서 위치 보기. 마우스를 올리면 무슨 파일인지 설명이 뜸."""
        box = ttk.Frame(parent)
        for k in keys:
            name, path, note = A.REFS[k]
            row = ttk.Frame(box)
            row.pack(anchor="w", fill="x")
            lb = tk.Label(row, text=f"📂 {name}", fg="#2563eb", cursor="pointinghand", font=("Helvetica", 12, "underline"))
            lb.pack(side="left")
            lb.bind("<Button-1>", lambda e, k=k: self._open_ref(k))
            fl = tk.Label(row, text="  📁 위치", fg="#6b7280", cursor="pointinghand")
            fl.pack(side="left")
            fl.bind("<Button-1>", lambda e, k=k: self._open_ref(k, reveal=True))
            W.Tooltip(lb, f"{note}\n\n{path}\n(클릭: 열기 · 📁: Finder 에서 위치 보기)", delay=350)
            W.Tooltip(fl, f"Finder 에서 이 파일/폴더가 있는 위치를 보여줘요\n{path}", delay=350)
        return box

    # ── 마우스 휠: 포인터 아래 스크롤 영역이 더 갈 수 있으면 그것을, 끝이면 바깥(창 전체)을 스크롤 ──
    def _wheel_setup(self):
        def can(w, up):
            try:
                lo, hi = w.yview()
            except Exception:
                return False
            if lo <= 0.0 and hi >= 1.0:
                return False
            return lo > 0.0 if up else hi < 1.0

        pend = {}

        def flush():
            for w, n in list(pend.items()):
                try:
                    w.yview_scroll(n, "units")
                except Exception:
                    pass
            pend.clear()

        def handler(e):
            d = e.delta
            if not d:
                return None
            up = d > 0
            try:
                w = self.root.winfo_containing(e.x_root, e.y_root)
            except Exception:
                w = None
            n = max(1, min(6, abs(d))) * (-1 if up else 1)
            while w is not None:
                if w.winfo_class() in ("Text", "Treeview", "Listbox", "Canvas") and can(w, up):
                    if not pend:
                        self.root.after(16, flush)     # 짧은 시간에 몰린 휠 이벤트는 한 번에 그려서 덜 끊기게
                    pend[w] = pend.get(w, 0) + n
                    return "break"
                w = getattr(w, "master", None)
            return None
        for cls in ("Text", "Treeview", "Listbox", "Canvas"):
            self.root.bind_class(cls, "<MouseWheel>", handler)
        self.root.bind_all("<MouseWheel>", handler)

    # ── ⚙ 설정: config.env 의 경로·값을 보고 고친다 ───────────────────
    def show_settings(self):
        import config as C
        win = tk.Toplevel(self.root)
        win.title("⚙ 설정 (경로와 값)")
        win.geometry("860x640")
        fr = ttk.Frame(win, padding=12)
        fr.pack(fill="both", expand=True)
        ttk.Label(fr, text=f"설정 파일: {C.config_path()}\n우선순위: 환경변수 > config.env > 기본값(작업 폴더 아래). 비워 두면 기본값을 씁니다. 상대 경로는 설정 파일이 있는 폴더 기준이에요.",
                  foreground="#6b7280", justify="left", wraplength=800).pack(anchor="w", pady=(0, 8))
        cv = tk.Canvas(fr, highlightthickness=0)
        sb = W.BigScroll(fr, cv.yview)
        cv.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        cv.pack(side="left", fill="both", expand=True)
        body = ttk.Frame(cv)
        cv.create_window((0, 0), window=body, anchor="nw", width=800)
        body.bind("<Configure>", lambda e: cv.configure(scrollregion=cv.bbox("all")))
        raw, now = C.read_file(), C.load()
        vars_ = {}
        for k, desc, is_path in C.FIELDS:
            row = ttk.Frame(body)
            row.pack(fill="x", pady=2)
            tk.Label(row, text=k, width=20, anchor="w", font=("Courier", 11, "bold")).pack(side="left")
            v = tk.StringVar(value=raw.get(k, ""))
            ttk.Entry(row, textvariable=v, width=48).pack(side="left", padx=4)
            tk.Label(row, text=desc, fg="#4b5563", anchor="w", justify="left", wraplength=320).pack(side="left", padx=4)
            vars_[k] = v
            ttk.Label(body, text=f"      지금 쓰는 값: {now.get(k, '')}", foreground="#9ca3af").pack(anchor="w")
        bar = ttk.Frame(win, padding=(12, 0, 12, 12))
        bar.pack(fill="x")

        def save(restart):
            upd = {k: v.get().strip() for k, v in vars_.items() if v.get().strip() != raw.get(k, "")}
            if not upd:
                messagebox.showinfo("설정", "바뀐 값이 없어요.", parent=win)
                return
            try:
                C.save(upd)
            except OSError as e:
                messagebox.showerror("설정", f"저장 못 했어요: {e}", parent=win)
                return
            if restart and not self.running:
                os.execv(sys.executable, [sys.executable, *sys.argv])
            messagebox.showinfo("설정", "저장했어요. 이 창을 닫고 도구를 다시 실행하면 새 경로로 동작해요.\n(이전 파일: config.env.bak)", parent=win)
            win.destroy()
        ttk.Button(bar, text="저장 + 지금 다시 시작", command=lambda: save(True)).pack(side="left")
        ttk.Button(bar, text="저장만", command=lambda: save(False)).pack(side="left", padx=8)
        ttk.Button(bar, text="닫기", command=win.destroy).pack(side="right")
        self._center(win)

    def _center(self, win, parent=None, size=None):
        """팝업을 부모 창(기본: 메인 창) 한가운데에 띄움. size=(w,h) 를 주면 그 크기로"""
        par = parent or self.root
        win.update_idletasks()
        w, h = size or (win.winfo_reqwidth(), win.winfo_reqheight())
        x = par.winfo_rootx() + (par.winfo_width() - w) // 2
        y = par.winfo_rooty() + (par.winfo_height() - h) // 3
        x = min(max(0, x), max(0, win.winfo_screenwidth() - w))
        y = min(max(0, y), max(0, win.winfo_screenheight() - h - 60))
        win.geometry(f"{w}x{h}+{x}+{y}")
        win.lift()

    def _info_popup(self, key):
        """ℹ — 이 버튼이 뭘 하는지 쉬운 말로 + 결과 예시"""
        a = self.actions[key]
        short, what, when, result = A.PLAIN.get(key, ("", a.desc, "", ""))
        win = tk.Toplevel(self.root)
        win.title("이 버튼은?")
        win.transient(self.root)
        fr = ttk.Frame(win, padding=14)
        fr.pack(fill="both", expand=True)
        tk.Label(fr, text=a.label, font=("Helvetica", 14, "bold"), anchor="w", justify="left", wraplength=520).pack(fill="x", pady=(0, 8))
        for head, body, col in (("🔹 뭐 하는 거예요?", what, "#111827"), ("🕐 언제 쓰나요?", when, "#111827"), ("📋 누르면 생기는 일", result, "#111827")):
            if body:
                tk.Label(fr, text=head, font=("Helvetica", 12, "bold"), anchor="w", fg="#1d4ed8").pack(fill="x", pady=(6, 0))
                tk.Label(fr, text=body, anchor="w", justify="left", wraplength=520, fg=col).pack(fill="x")
        if a.shops == "some":
            tk.Label(fr, text="👥 선택한 샵이 대상이에요 (실행 전 확인창이 떠요)", anchor="w", fg="#6b7280").pack(fill="x", pady=(8, 0))
        if a.risk != "read":
            tk.Label(fr, text="⛔ 제출·게시·발송은 하지 않아요", anchor="w", fg="#b45309").pack(fill="x")
        ex = A.EXAMPLE.get(key)
        if ex:
            tk.Label(fr, text="🧾 결과 예시", font=("Helvetica", 12, "bold"), anchor="w", fg="#1d4ed8").pack(fill="x", pady=(10, 2))
            t = tk.Text(fr, bg=BG, fg=FG, font=("Menlo", 11), height=min(18, ex.count("\n") + 1), width=72, wrap="none", padx=8, pady=6)
            t.insert("1.0", ex)
            t.config(state="disabled")
            t.pack(fill="x")
        ttk.Button(fr, text="닫기", command=win.destroy).pack(anchor="e", pady=(10, 0))
        win.bind("<Escape>", lambda e: win.destroy())
        self._center(win)

    def _ref_popup(self, keys, title):
        """📂 아이콘을 누르면 뜨는 작은 상자 — 파란 글씨=열기, 📁=Finder 위치"""
        win = tk.Toplevel(self.root)
        win.title("참고 자료")
        win.transient(self.root)
        fr = ttk.Frame(win, padding=12)
        fr.pack(fill="both", expand=True)
        tk.Label(fr, text=f"📂 {title} — 참고 자료", font=("Helvetica", 13, "bold"), anchor="w").pack(fill="x", pady=(0, 6))
        for k in keys:
            name, path, note = A.REFS[k]
            row = ttk.Frame(fr)
            row.pack(fill="x", pady=3)
            lb = tk.Label(row, text=name, fg="#2563eb", cursor="pointinghand", font=("Helvetica", 12, "underline"), anchor="w")
            lb.pack(anchor="w")
            lb.bind("<Button-1>", lambda e, k=k: self._open_ref(k))
            fl = tk.Label(row, text="📁 위치 보기", fg="#6b7280", cursor="pointinghand", font=("Helvetica", 11))
            fl.pack(anchor="w")
            fl.bind("<Button-1>", lambda e, k=k: self._open_ref(k, reveal=True))
            tk.Label(row, text=note, fg="#4b5563", anchor="w", justify="left", wraplength=420).pack(anchor="w")
        ttk.Button(fr, text="닫기", command=win.destroy).pack(anchor="e", pady=(8, 0))
        win.bind("<Escape>", lambda e: win.destroy())
        self._center(win)

    def show_refs(self):
        win = tk.Toplevel(self.root)
        win.title("참고 자료 모음")
        win.geometry("760x600")
        cv = tk.Canvas(win, highlightthickness=0)
        sb = W.BigScroll(win, cv.yview)
        cv.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        cv.pack(fill="both", expand=True)
        fr = ttk.Frame(cv, padding=12)
        cv.create_window((0, 0), window=fr, anchor="nw", width=720)
        fr.bind("<Configure>", lambda e: cv.configure(scrollregion=cv.bbox("all")))
        ttk.Label(fr, text="스크립트·GUI 가 읽는 파일과 폴더입니다. 파란 글씨를 누르면 열려요.", foreground="#6b7280").pack(anchor="w", pady=(0, 8))
        groups = [("자주 고치는 데이터", ["xlsx", "shops", "current", "list187", "hold"]),
                  ("기록", ["logs", "uploads"]),
                  ("폴더", ["assets", "out", "scripts"]),
                  ("설정과 설명서", ["config", "guide"])]
        for title, keys in groups:
            tk.Label(fr, text=title, font=("Helvetica", 13, "bold"), anchor="w").pack(fill="x", pady=(10, 2))
            for k in keys:
                name, path, note = A.REFS[k]
                row = ttk.Frame(fr)
                row.pack(fill="x", pady=1)
                lb = tk.Label(row, text=f"📂 {name}", fg="#2563eb", cursor="pointinghand", font=("Helvetica", 12, "underline"), width=26, anchor="w")
                lb.pack(side="left")
                lb.bind("<Button-1>", lambda e, k=k: self._open_ref(k))
                fl = tk.Label(row, text="📁", fg="#6b7280", cursor="pointinghand")
                fl.pack(side="left", padx=4)
                fl.bind("<Button-1>", lambda e, k=k: self._open_ref(k, reveal=True))
                tk.Label(row, text=note, fg="#4b5563", anchor="w", justify="left", wraplength=320).pack(side="left", fill="x", expand=True)
        win.bind("<Escape>", lambda e: win.destroy())

    # ── 단계 페이지 ───────────────────────────────────────
    def _on_cv(self, e):
        self.cv.itemconfigure(self.page_win, width=e.width)
        for lb in self._wrap:
            try:
                lb.config(wraplength=max(120, e.width - 420))
            except tk.TclError:
                pass

    def _step_move(self, d):
        i = max(0, min(len(A.STEPS) - 1, A.STEPS.index(self.step) + d))
        self._goto(A.STEPS[i])

    def _goto(self, step):
        self.step = step
        self.step_var.set(A.STEP_LABEL[step])
        self.lbl_step.config(text=H.STEP_HELP[step], wraplength=max(200, self.cv.winfo_width() - 20))
        self.btn_stepref.state(["!disabled"] if step in A.STEP_REFS else ["disabled"])
        self._wrap.append(self.lbl_step)
        self._render_page()

    def _render_page(self):
        for w in self.page.winfo_children():
            w.destroy()
        self._wrap = [self.lbl_step]
        self.cv.yview_moveto(0)
        pg, st = self.page, self.step
        if st == "정석":
            tk.Label(pg, text="이미 폰 테스트를 거친 샵은 기존 방식 그대로 두고, 정석은 앞으로 들어오는 asset 샵부터 적용해요.\n(③ 새로 만들기 전 확인창이 테스트를 거친 샵을 경고해요)",
                     anchor="w", justify="left", bg="#fef3c7", fg="#92400e", padx=10, pady=6).pack(fill="x", pady=(0, 6))
            self._wrap.append(pg.winfo_children()[-1])
            mrow = ttk.Frame(pg)
            mrow.pack(fill="x", pady=(0, 4))
            ttk.Label(mrow, text="보기:").pack(side="left", padx=(0, 6))
            for val, txt in (("order", "진행 순서대로"), ("freq", "⚡ 자주 쓰는 순서로")):
                ttk.Radiobutton(mrow, text=txt, value=val, variable=self.std_mode, command=self._render_page).pack(side="left", padx=4)
            n = 0
            if self.std_mode.get() == "freq":
                if self._usage is None:
                    self._usage = A.usage_counts(self.actions)
                notes = {k: nt for _, ss in A.STANDARD for k, nt in ss if k in self.actions}
                tk.Label(pg, text="터미널 기록과 이 도구 로그에서 스크립트 이름이 나온 횟수로 정렬했어요 (내용은 읽지 않아요). 진행 순서와 다를 수 있으니 처음이면 '진행 순서대로'를 보세요.",
                         anchor="w", justify="left", fg="#6b7280").pack(fill="x", pady=(0, 4))
                self._wrap.append(pg.winfo_children()[-1])
                for key in sorted(notes, key=lambda k: -self._usage.get(k, 0)):
                    n += 1
                    self._card(pg, key, n, f"{notes[key]}   · 기록 {self._usage.get(key, 0)}회")
                steps_iter = []
            else:
                steps_iter = A.STANDARD
            for title, steps in steps_iter:
                tk.Label(pg, text=title, anchor="w", font=("Helvetica", 13, "bold")).pack(fill="x", pady=(10, 0))
                for key, note in steps:
                    n += 1
                    if key in self.actions:
                        self._card(pg, key, n, note)
                    else:
                        col = {"👥": ("#dbeafe", "#1e3a8a"), "⏳": ("#f3f4f6", "#374151"), "👉": ("#fef3c7", "#92400e")}.get(key, ("#f3f4f6", "#374151"))
                        lb = tk.Label(pg, text=f"{n}   {key}  {note}", anchor="w", justify="left", bg=col[0], fg=col[1], padx=10, pady=6)
                        lb.pack(fill="x", pady=4)
                        self._wrap.append(lb)
        elif st == "시작":
            gb = ttk.Button(pg, text="⭐ 정석 배포 단계로 가기 (여러 샵, 처음부터 끝까지)", command=lambda: self._goto("정석"))
            gb.pack(anchor="w", pady=(0, 10))
            row = ttk.Frame(pg)
            row.pack(fill="x", pady=(0, 8))
            ttk.Label(row, text="하려는 일", font=("Helvetica", 13, "bold")).pack(side="left", padx=(0, 8))
            cb = ttk.Combobox(row, state="readonly", values=[t for t, _ in A.SCENARIOS])
            cb.current(self.scn_var.get())
            cb.pack(side="left", fill="x", expand=True)
            cb.bind("<<ComboboxSelected>>", lambda e: (self.scn_var.set(cb.current()), self._render_page()))
            title, steps = A.SCENARIOS[self.scn_var.get()]
            tk.Label(pg, text="위에서부터 차례로 누르세요", anchor="w", fg="#6b7280").pack(fill="x", pady=(0, 4))
            n = 0
            for key, note in steps:
                n += 1
                if key in self.actions:
                    self._card(pg, key, n, note)
                else:                                  # 사람이 하는 단계 (👥 샵 선택 / ⏳ 기다림 / 👉 직접)
                    col = {"👥": ("#dbeafe", "#1e3a8a"), "⏳": ("#f3f4f6", "#374151"), "👉": ("#fef3c7", "#92400e")}.get(key, ("#f3f4f6", "#374151"))
                    lb = tk.Label(pg, text=f"{n}   {key}  {note}", anchor="w", justify="left", bg=col[0], fg=col[1], padx=10, pady=6)
                    lb.pack(fill="x", pady=4)
                    self._wrap.append(lb)
        else:
            if st == "재료":
                row = ttk.Frame(pg)
                row.pack(fill="x", pady=(0, 6))
                ttk.Label(row, text="asset 폴더명 (비우면 가장 최근):").pack(side="left")
                ttk.Entry(row, textvariable=self.asset_var, width=16).pack(side="left", padx=6)
            if st == "도구":
                row = ttk.Frame(pg)
                row.pack(fill="x", pady=(0, 6))
                ttk.Label(row, text="날짜(YYYYMMDD) — todo_check 용:").pack(side="left")
                ttk.Entry(row, textvariable=self.date_var, width=10).pack(side="left", padx=6)
            for a in self.actions.values():
                if a.tab == st:
                    self._card(pg, a.key)
        self.root.update_idletasks()
        self._on_cv(type("E", (), {"width": self.cv.winfo_width()})())

    def _card(self, parent, key, num=None, note=None):
        """버튼은 글자 크기만큼만(가로로 길게 늘이지 않음), 설명은 그 아래 한 줄"""
        a = self.actions[key]
        card = ttk.Frame(parent)
        card.pack(fill="x", pady=4)
        top = ttk.Frame(card)
        top.pack(fill="x")
        indent = 0
        if num:
            tk.Label(top, text=str(num), bg="#dbeafe", fg="#1e3a8a", font=("Helvetica", 12, "bold"), width=2).pack(side="left", padx=(0, 8))
            indent = 32
        ttk.Button(top, text=a.label, style="Card.TButton", command=lambda k=key: self.start(k)).pack(side="left")
        short = note if note is not None else A.SHORT.get(key, "")
        if a.shops == "some":
            short = ("👥 " + short).strip()
        if note is not None and A.SHORT.get(key):
            short = f"{short} — {A.SHORT[key]}"
        W.Tooltip(top.winfo_children()[-1], a.desc or a.label, delay=600)
        ib = ttk.Button(top, text="ℹ", width=3, command=lambda k=key: self._info_popup(k))
        ib.pack(side="left", padx=(6, 0))
        W.Tooltip(ib, "이 버튼이 뭘 하는지 쉬운 말로 + 결과 예시")
        cb = ttk.Button(top, text="⌨", width=3, command=lambda k=key: self.copy_cmd(k))
        cb.pack(side="left", padx=(6, 0))
        W.Tooltip(cb, "실행하지 않고 이 작업의 터미널 명령어만 복사해요.\n지금 선택한 샵·OS 로 만들어 줘서, 다른 터미널 창에 붙여넣어 동시에 돌릴 수 있어요.")
        if key in A.ACTION_REFS:
            rb = ttk.Button(top, text="📂", width=3, command=lambda k=key: self._ref_popup(A.ACTION_REFS[k], self.actions[k].label))
            rb.pack(side="left", padx=(6, 0))
            W.Tooltip(rb, "이 작업이 읽는 파일·폴더 보기 (눌러서 열기)")
        if key in A.RESULT_DIRS:
            fb = ttk.Button(top, text="📁", width=3, command=lambda k=key: self._open_dir(A.RESULT_DIRS[k]))
            fb.pack(side="left", padx=(6, 0))
            W.Tooltip(fb, f"결과 파일이 저장되는 폴더 열기\n{A.RESULT_DIRS[key]}\n({A.RESULT_NOTE.get(key, '')})")
        if short:   # 설명은 버튼 오른쪽에 (세로 공간 절약)
            lb = W.SelLabel(top, text=short, foreground="#6b7280", font=("Helvetica", 12))
            lb.pack(side="left", fill="x", expand=True, padx=(12, 0))
        if a.needs_os:
            self._os_toggle(card).pack(anchor="w", padx=(indent, 0), pady=(3, 0))

    def _update_hint(self):
        n = len(self.sel)
        if not n:
            self.lbl_hint.config(text="👉 1) 왼쪽에서 샵을 고르세요 (더블클릭 / 아이디 붙여넣기)", fg="#b91c1c")
        else:
            self.lbl_hint.config(text=f"👉 샵 {n}개 선택됨" + (f" · OS {self.os_var.get()}" if self.os_var.get() else "") + " — 아래에서 하려는 일을 고르세요", fg="#15803d")

    def show_help(self, section="시작"):
        win = tk.Toplevel(self.root)
        win.title("도움말")
        win.geometry("700x640")
        t = tk.Text(win, wrap="word", font=("Helvetica", 13), padx=14, pady=10, spacing1=2, spacing3=2)
        sb = ttk.Scrollbar(win, command=t.yview)
        t.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        t.pack(fill="both", expand=True)
        t.tag_configure("h", font=("Helvetica", 15, "bold"), foreground="#1d4ed8", spacing1=12, spacing3=4)
        t.tag_configure("cur", background="#fef9c3")
        if section != "시작":
            t.insert("end", f"지금 단계 — {A.STEP_LABEL[section]}\n", "h")
            t.insert("end", H.STEP_HELP[section] + "\n", "cur")
        for chunk in H.HELP.split("## ")[1:]:
            title, _, body = chunk.partition("\n")
            t.insert("end", title + "\n", "h")
            t.insert("end", body.strip() + "\n")
        t.config(state="disabled")
        win.bind("<Escape>", lambda e: win.destroy())

    # ── 환경 점검 ─────────────────────────────────────────
    def _init_env(self):
        self.env["PATH"] = login_path()
        self._check_env()

    def _check_env(self):
        drive = A.D.exists()
        import shutil
        fl = shutil.which("flutter", path=self.env.get("PATH"))
        adb = shutil.which("adb", path=self.env.get("PATH"))
        tk_v = f"tk {tk.TkVersion}"
        self.q.put(("env", (drive, bool(fl), bool(adb), tk_v)))

    def _apply_env(self, drive, fl, adb, tk_v):
        self.lbl_drive.config(text="💾 작업 폴더 ●있음" if drive else "💾 작업 폴더 ✖ 없음", foreground="#15803d" if drive else "#b91c1c")
        ok = fl and adb
        self.lbl_tools.config(text=f"🛠 flutter {'●' if fl else '✖'}  adb {'●' if adb else '✖'}  {tk_v}", foreground="#15803d" if ok else "#b45309")

    # ── 샵 선택 ───────────────────────────────────────────
    def _pick_count(self):
        """표에서 끌거나 클릭해 고른 줄 수"""
        n = len(self.tree.selection())
        self.lbl_pick.config(text=f"✋ 표에서 고른 샵 {n}개 · 작업 대상(선택 목록) {len(self.sel)}개  (끌어서 여러 개 · ⌘/Shift 클릭도 됨)" if n else (f"작업 대상(선택 목록) {len(self.sel)}개" if self.sel else ""))
        m = len(self.sel_tree.selection())
        self.lbl_sel.config(text=f"작업 대상 {len(self.sel)}개 선택" + (f" · 이 표에서 {m}개 고름" if m else ""))

    def _filter(self):
        q = self.q_var.get().strip().lower()
        keep = {self.tree.set(i, "id") for i in self.tree.selection()}   # 상태 갱신·정렬로 다시 그려도 고른 줄은 그대로
        self.tree.delete(*self.tree.get_children())
        shown = 0
        rows = [(sid, nm) for sid, nm in self.shops if not q or q in sid.lower() or q in nm.lower()]
        if self._sort:
            col, rev = self._sort
            if col in ("chk", "and", "ios"):
                idx = ("chk", "and", "ios").index(col)
                rows.sort(key=lambda r: ST.SORT_ORDER.get(self.status.get(r[0], (ST.NONE,) * 3)[idx], 2), reverse=rev)
            else:
                rows.sort(key=lambda r: (r[0] if col == "id" else r[1]).lower(), reverse=rev)
        for sid, nm in rows:
            iid = self.tree.insert("", "end", values=(sid, nm, *self.status.get(sid, (ST.NONE,) * 3)))
            if sid in keep:
                self.tree.selection_add(iid)
            shown += 1
        self.lbl_count.config(text=f"배포 가능 {len(self.shops)}개 중 {shown}개 표시 (제외·보류 샵은 목록에 없음)")

    def _refresh_status(self):
        """샵 목록의 상태 열을 기록 파일에서 다시 읽는다 (읽기 전용). 파일이 없거나 깨져 있어도 화면은 그대로 뜬다."""
        try:
            only = ST.android_only(A.LISTCSV, A.CURRENT)
            self.android_only = set(only)
            self.status = ST.build(A.LOGS, [sid for sid, _ in self.shops], only)
        except Exception as e:   # 기록을 못 읽어도 도구는 계속 쓸 수 있어야 함
            print("상태 열을 못 읽음:", e, file=sys.stderr)
            self.status = {}

    def _sort_by(self, col):
        """열 머리글을 누르면 정렬, 같은 열을 또 누르면 반대 순서, 세 번째는 원래 순서"""
        if self._sort and self._sort[0] == col:
            self._sort = (col, True) if not self._sort[1] else None
        else:
            self._sort = (col, False)
        names = {"id": "shop_id", "name": "앱 이름", "chk": "검사", "and": "안드", "ios": "iOS"}
        for c, t_ in names.items():
            mark = ""
            if self._sort and self._sort[0] == c:
                mark = " ▼" if self._sort[1] else " ▲"
            self.tree.heading(c, text=t_ + mark)
        self._filter()

    def _resolve(self, tok):
        """입력 한 덩어리 → (shop_id, "") 또는 (None, 이유). 아이디 정확 일치 → 앱 이름 일치 → 하나로 좁혀지는 부분 일치."""
        if tok in self.names:
            return tok, ""
        low = tok.lower()
        exact = [s for s, n in self.shops if n.lower() == low or s.lower() == low]
        if len(exact) == 1:
            return exact[0], ""
        part = [s for s, n in self.shops if low in n.lower() or low in s.lower()]
        if len(part) == 1 and len(tok) >= 2:
            return part[0], ""
        if len(part) > 1:
            return None, f"'{tok}' 와 맞는 샵이 {len(part)}개 ({', '.join(part[:4])}{'…' if len(part) > 4 else ''}) — 검색칸에서 골라 주세요"
        row = self.allrows.get(tok)
        if row:
            return None, f"제외/보류 샵 ({row[0]}: {row[2][:40]})"
        return None, "샵 목록에 없는 글자 (철자 확인)"

    def _add_ids(self, toks):
        """찾은 것은 선택에 넣고, 못 찾은 것은 이유를 알려 준 뒤 첫 번째를 검색칸에 넣어 목록에서 고르게 한다."""
        rejected, first_bad, added, dup = [], None, [], []
        self._snap()
        for t in toks:
            if not t:
                continue
            sid, why = self._resolve(t)
            if sid:
                if sid not in self.sel:
                    self.sel.append(sid)
                    added.append(sid)
                else:
                    dup.append(sid)
            else:
                rejected.append(f"• {t} — {why}")
                first_bad = first_bad or t
        self._render_sel()
        if added or dup or rejected:
            nm = ", ".join(self.names.get(x, x) for x in added[:4]) + (" …" if len(added) > 4 else "")
            parts = ([f"✅ {len(added)}개 선택에 추가됨" + (f" ({nm})" if nm else "")] if added else []) \
                + ([f"이미 선택돼 있음 {len(dup)}개"] if dup else []) + ([f"⚠ 못 찾음 {len(rejected)}개"] if rejected else [])
            self.toast("\n".join(parts) if len(parts) > 1 else parts[0], "ok" if added else "warn")
        if rejected:
            self.q_var.set(first_bad)
            messagebox.showwarning("추가되지 않은 항목", "못 찾아서 넣지 않았습니다:\n\n" + "\n".join(rejected[:10]) + ("\n…" if len(rejected) > 10 else "")
                                   + f"\n\n'{first_bad}' 를 왼쪽 검색칸에 넣어 두었어요. 목록에서 직접 골라 주세요.")
        return len(rejected)

    def _enter_input(self, _e=None):
        toks = [t for t in re.split(r"[\s,;]+", self.q_var.get().strip()) if t]
        if not toks:
            return
        if len(toks) == 1:
            sid, _why = self._resolve(toks[0])
            kids = self.tree.get_children()
            if sid:
                self._add_ids([sid])
                self.q_var.set("")
            elif kids:
                self.lbl_count.config(text=f"'{toks[0]}' 와 맞는 샵 {len(kids)}개 — 목록에서 더블클릭해서 고르세요")
            else:
                self._add_ids(toks)
            return
        self.q_var.set("")
        self._add_ids(toks)

    def _on_paste(self, _e=None):
        self._paste_add()
        return "break"

    def _paste_add(self):
        """클립보드의 줄/공백/쉼표로 나뉜 아이디(또는 앱 이름)를 한 번에 선택 목록에 넣는다."""
        try:
            text = self.root.clipboard_get()
        except tk.TclError:
            self.lbl_count.config(text="클립보드가 비어 있음")
            return
        toks = []
        for t in re.split(r"[\s,;]+", text):
            t = t.strip().strip("`'\"")
            if t and t not in toks:
                toks.append(t)
        if not toks:
            return
        before = len(self.sel)
        if len(toks) == 1 and not self._resolve(toks[0])[0]:     # 한 단어인데 못 찾음 → 검색어로 취급 (팝업 없이)
            self.q_var.set(toks[0])
            return
        self.q_var.set("")
        bad = self._add_ids(toks)
        added = len(self.sel) - before
        msg = f"붙여넣기: {added}개 추가"
        if len(toks) - added - bad > 0:
            msg += f" · 이미 선택됨 {len(toks) - added - bad}개"
        if bad:
            msg += f" · 못 찾음 {bad}개"
        self.lbl_count.config(text=msg)

    def _paint_os(self):
        alive = []
        for lb, v, col in self.os_btns:
            try:
                on = self.os_var.get() == v
                lb.config(bg=col if on else "#e5e7eb", fg="white" if on else "#6b7280")
                alive.append((lb, v, col))
            except tk.TclError:
                pass
        self.os_btns = alive

    def _os_toggle(self, parent):
        """OS 가 필요한 버튼 줄에만 붙는 작은 선택 토글"""
        row = ttk.Frame(parent)
        ttk.Label(row, text="OS 선택:", foreground="#b45309").pack(side="left", padx=(0, 6))
        for v, txt, col in (("android", "🤖 Android", "#16a34a"), ("ios", "🍎 iOS", "#2563eb")):
            lb = tk.Label(row, text=txt, font=("Helvetica", 12, "bold"), padx=10, pady=2, cursor="pointinghand")
            lb.pack(side="left", padx=(0, 4))
            lb.bind("<Button-1>", lambda e, v=v: self.os_var.set(v))
            self.os_btns.append((lb, v, col))
        self._paint_os()
        return row

    def _add_from_tree(self):
        self._add_ids([self.tree.set(i, "id") for i in self.tree.selection()])

    def toast(self, msg, kind="ok", ms=2600):
        """애플 스타일 알림: 둥근 알약 모양, 어두운 반투명 배경 + 흰 글씨, 부드럽게 나타났다 사라짐"""
        import tkinter.font as tkfont
        try:
            if getattr(self, "_toast", None):
                self._toast.destroy()
        except tk.TclError:
            pass
        icon = {"ok": "✓", "info": "ⓘ", "warn": "!"}[kind]
        tint = {"ok": "#30d158", "info": "#0a84ff", "warn": "#ff9f0a"}[kind]
        font = tkfont.Font(family="Helvetica Neue", size=13)
        lines = msg.split("\n")
        tw = max(font.measure(x) for x in lines)
        lh = font.metrics("linespace")
        padx, pady, ic = 22, 14, 30
        w, h = tw + padx * 2 + ic, lh * len(lines) + pady * 2
        win = tk.Toplevel(self.root)
        win.overrideredirect(True)
        transparent = False
        try:
            win.attributes("-transparent", True)
            win.configure(bg="systemTransparent")
            transparent = True
        except tk.TclError:
            pass
        try:
            win.attributes("-topmost", True)
            win.attributes("-alpha", 0.0)
        except tk.TclError:
            pass
        bg = "systemTransparent" if transparent else "#1c1c1e"
        cv = tk.Canvas(win, width=w, height=h, bg=bg, highlightthickness=0, bd=0)
        cv.pack()
        r = min(h // 2, 26)      # 둥근 모서리 (한 줄이면 완전한 알약)
        pts = [r, 0, w - r, 0, w, 0, w, r, w, h - r, w, h, w - r, h, r, h, 0, h, 0, h - r, 0, r, 0, 0]
        cv.create_polygon(pts, smooth=True, fill="#2c2c2e", outline="#48484a")
        cv.create_oval(padx - 4, pady, padx - 4 + 20, pady + 20, fill=tint, outline="")
        cv.create_text(padx - 4 + 10, pady + 10, text=icon, fill="white", font=("Helvetica Neue", 11, "bold"))
        cv.create_text(padx + ic, h // 2, text=msg, fill="#f5f5f7", font=font, anchor="w", justify="left")
        self.root.update_idletasks()
        x = self.root.winfo_rootx() + (self.root.winfo_width() - w) // 2
        y = self.root.winfo_rooty() + self.root.winfo_height() - h - 36
        win.geometry(f"{w}x{h}+{x}+{y}")
        self._toast = win

        def fade(a, step, done):
            if not win.winfo_exists():
                return
            try:
                win.attributes("-alpha", max(0.0, min(0.96, a)))
            except tk.TclError:
                pass
            if (step > 0 and a < 0.96) or (step < 0 and a > 0):
                self.root.after(18, lambda: fade(a + step, step, done))
            else:
                done()
        fade(0.0, 0.12, lambda: self.root.after(ms, lambda: fade(0.96, -0.08, lambda: win.destroy() if win.winfo_exists() else None)))

    def _open_dir(self, path):
        if not path.exists():
            self.toast("폴더가 아직 없어요", "warn")
            return
        subprocess.Popen(["open", str(path)])

    def _copy_sel(self, only_selected=True):
        """선택된 샵 복사: 표에서 고른 것이 있으면 그것만, 없으면 전부 (아이디 한 줄에 하나)"""
        rows = self.sel_tree.selection() if only_selected else ()
        ids = [self.sel_tree.set(i, "id") for i in rows] or list(self.sel)
        if not ids:
            self.toast("복사할 샵이 없어요", "warn")
            return "break"
        self.root.clipboard_clear()
        self.root.clipboard_append("\n".join(ids))
        self.toast(f"📋 샵 {len(ids)}개 아이디를 복사했어요 (붙여넣기 하면 한 줄에 하나)", "info")
        return "break"

    def _snap(self):
        """선택을 바꾸기 직전 상태를 저장 (↩ 되돌리기용, 최근 30번)"""
        if not self.undo or self.undo[-1] != self.sel:
            self.undo.append(list(self.sel))
            del self.undo[:-30]

    def _undo_sel(self):
        if not self.undo:
            messagebox.showinfo("되돌리기", "되돌릴 이전 선택이 없어요.")
            return
        self.sel = self.undo.pop()
        self._render_sel()
        self.toast(f"↩ 이전 선택으로 되돌렸어요 (지금 {len(self.sel)}개)", "info")

    def _remember_run(self, shops):
        """작업을 시작한 샵 묶음을 기억 (바로 앞 묶음들을 다시 불러오기 위해)"""
        shops = [s for s in shops]
        if shops and (not self.runsets or self.runsets[-1] != shops):
            self.runsets.append(shops)
            del self.runsets[:-8]
        self._render_prev()
        self._save_state()

    def _render_prev(self):
        pass   # 예전 '직전 작업 샵' 줄은 🔖 북마크 창의 '최근 실행' 목록으로 옮겼음

    # ── 샵 북마크 (이름 + 메모) ─────────────────────────
    def _apply_shops(self, shops, add):
        self._snap()
        shops = [x for x in shops if x in self.names]
        self.sel = list(dict.fromkeys((self.sel if add else []) + shops))
        self._render_sel()
        self.toast(f"🔖 샵 {len(shops)}개를 {'더했어요' if add else '불러왔어요'} (지금 {len(self.sel)}개)", "ok")

    def _mark_form(self, title, name, memo, shops, done, parent=None):
        parent = parent or self.root
        w = tk.Toplevel(parent)
        w.title(title)
        w.transient(parent)          # 부모(북마크 창)가 닫히면 같이 닫히고, 항상 그 위에 뜸
        f = ttk.Frame(w, padding=14)
        f.pack(fill="both", expand=True)
        ttk.Label(f, text="이름 (짧게)").pack(anchor="w", pady=(0, 2))
        ev = tk.StringVar(value=name)
        e = ttk.Entry(f, textvariable=ev)
        e.pack(fill="x")
        W.edit_keys(e, self.root)
        sh_row = ttk.Frame(f)
        sh_row.pack(fill="x", pady=(10, 2))
        lb_sh = ttk.Label(sh_row, text="")
        lb_sh.pack(side="left")
        ts = tk.Text(f, height=3, wrap="word", font=("Helvetica", 12))
        ts.insert("1.0", " ".join(shops))
        ts.pack(fill="x")
        W.edit_keys(ts, self.root)

        def parse_shops():
            out, bad = [], []
            for tok in re.split(r"[\s,;]+", ts.get("1.0", "end-1c")):
                tok = tok.strip().strip("`'\"")
                if not tok:
                    continue
                sid = self._resolve(tok)[0]
                if sid:
                    if sid not in out:
                        out.append(sid)
                else:
                    bad.append(tok)
            return out, bad

        def count(*_):
            o, b = parse_shops()
            lb_sh.config(text=f"샵 {len(o)}개" + (f" · 못 찾음 {len(b)}개: {', '.join(b[:3])}" if b else "") + "  (아이디/앱 이름, 공백·쉼표·줄바꿈 구분)")
        ts.bind("<KeyRelease>", count, add="+")

        def from_sel():
            ts.delete("1.0", "end")
            ts.insert("1.0", " ".join(self.sel))
            count()

        def from_clip():
            try:
                ts.insert("end", " " + self.root.clipboard_get())
            except tk.TclError:
                pass
            count()
        ttk.Button(sh_row, text="📋 붙여넣기 추가", command=from_clip).pack(side="right")
        ttk.Button(sh_row, text="↩ 지금 선택 가져오기", command=from_sel).pack(side="right", padx=4)
        count()
        ttk.Label(f, text="메모 (뭐랑 같이 했는지, 어디까지 했는지 등)").pack(anchor="w", pady=(10, 2))
        t = tk.Text(f, height=3, wrap="word", font=("Helvetica", 12))
        t.insert("1.0", memo)
        t.pack(fill="both", expand=True)
        W.edit_keys(t, self.root)

        def ok():
            nm = ev.get().strip()
            if not nm:
                messagebox.showinfo("이름", "이름을 적어 주세요.", parent=w)
                return
            o, b = parse_shops()
            if not o:
                messagebox.showinfo("샵", "샵을 1개 이상 적어 주세요. (위 칸에 아이디나 앱 이름)", parent=w)
                return
            if b and not messagebox.askyesno("못 찾은 샵", f"못 찾은 글자 {len(b)}개는 빼고 저장할까요?\n{', '.join(b[:6])}", parent=w):
                return
            done(nm, t.get("1.0", "end-1c").strip(), o)
            w.destroy()
        row = ttk.Frame(f)
        row.pack(fill="x", pady=(8, 0))
        w.bind("<Return>", lambda e: (ok(), "break")[1])          # 메모 칸에서도 Enter = 저장 (줄바꿈은 Shift+Enter)
        t.bind("<Return>", lambda e: (ok(), "break")[1])
        t.bind("<Shift-Return>", lambda e: (t.insert("insert", "\n"), "break")[1])
        w.bind("<Escape>", lambda e: w.destroy())
        ttk.Label(row, text="Enter = 저장 · Esc = 취소 · 메모 줄바꿈 = Shift+Enter", foreground="#6b7280").pack(side="left")
        ttk.Button(row, text="저장", command=ok).pack(side="right")
        ttk.Button(row, text="취소", command=w.destroy).pack(side="right", padx=6)
        self._center(w, parent, (520, 420))
        w.lift()
        w.focus_force()
        e.focus_set()
        w.grab_set()

    def show_marks(self):
        if getattr(self, "_marks_win", None) and self._marks_win.winfo_exists():
            self._marks_win.deiconify()
            self._marks_win.lift()
            return
        win = self._marks_win = tk.Toplevel(self.root)
        win.title("🔖 샵 북마크")
        win.transient(self.root)
        f = ttk.Frame(win, padding=10)
        f.pack(fill="both", expand=True)
        ttk.Label(f, text="자주 같이 쓰는 샵 묶음에 이름과 메모를 붙여 저장해요. 더블클릭하면 선택 목록을 그 묶음으로 바꿔요 (아래 최근 실행도 같아요).", foreground="#4b5563", wraplength=780).pack(anchor="w")
        top = ttk.LabelFrame(f, text="저장해 둔 북마크", padding=6)
        top.pack(fill="both", expand=True, pady=(8, 6))
        cols = ("name", "n", "memo")
        tv = ttk.Treeview(top, columns=cols, show="headings", height=8, selectmode="browse")
        for c, t_, w_, st in (("name", "이름", 200, False), ("n", "샵 수", 60, False), ("memo", "메모", 480, True)):
            tv.heading(c, text=t_)
            tv.column(c, width=w_, stretch=st)
        sb = W.BigScroll(top, tv.yview)
        tv.configure(yscrollcommand=sb.set)
        sb.pack(side="right", fill="y")
        tv.pack(side="left", fill="both", expand=True)
        detail = ttk.Label(f, text="", wraplength=780, justify="left", foreground="#1f2937")
        detail.pack(fill="x", pady=2)
        bar = ttk.Frame(f)
        bar.pack(fill="x")
        low = ttk.LabelFrame(f, text="🕘 최근 실행한 샵 묶음 (자동 기록) — 필요하면 북마크로 저장", padding=6)
        low.pack(fill="both", expand=True, pady=(8, 0))
        tr = ttk.Treeview(low, columns=("n", "shops"), show="headings", height=5, selectmode="browse")
        tr.heading("n", text="샵 수")
        tr.heading("shops", text="샵")
        tr.column("n", width=60, stretch=False)
        tr.column("shops", width=640, stretch=True)
        sb2 = W.BigScroll(low, tr.yview)
        tr.configure(yscrollcommand=sb2.set)
        sb2.pack(side="right", fill="y")
        tr.pack(side="left", fill="both", expand=True)
        bar2 = ttk.Frame(f)
        bar2.pack(fill="x", pady=(4, 0))

        def label(sh):
            return ", ".join(f"{x}({self.names.get(x, '')})" for x in sh)

        def refresh():
            tv.delete(*tv.get_children())
            for i, m in enumerate(self.marks):
                tv.insert("", "end", iid=str(i), values=(m["name"], len(m["shops"]), m.get("memo", "").replace("\n", " ")))
            tr.delete(*tr.get_children())
            for i, sh in enumerate(reversed(self.runsets)):
                tr.insert("", "end", iid=str(len(self.runsets) - 1 - i), values=(len(sh), ", ".join(sh)))
            detail.config(text="")

        def cur_mark():
            sel = tv.selection()
            return self.marks[int(sel[0])] if sel else None

        def cur_run():
            sel = tr.selection()
            return self.runsets[int(sel[0])] if sel else None

        tv.bind("<<TreeviewSelect>>", lambda e: detail.config(text=(("메모: " + cur_mark().get("memo", "") + "\n" if cur_mark().get("memo") else "") + label(cur_mark()["shops"])) if cur_mark() else ""))
        tr.bind("<<TreeviewSelect>>", lambda e: detail.config(text=label(cur_run()) if cur_run() else ""))

        def use(add, src):
            v = src()
            sh = v["shops"] if isinstance(v, dict) else v
            if not sh:
                messagebox.showinfo("선택", "먼저 목록에서 하나를 고르세요.", parent=win)
                return
            self._apply_shops(sh, add)

        def save_new(shops):
            def done(nm, memo, shops):
                self.marks.append({"name": nm, "memo": memo, "shops": list(shops), "at": datetime.now().strftime("%m/%d %H:%M")})
                self._save_state()
                refresh()
                self.toast(f"🔖 '{nm}' 북마크를 저장했어요", "ok")
            self._mark_form("북마크 저장", datetime.now().strftime("%m/%d "), "", shops, done, win)

        def edit():
            m = cur_mark()
            if not m:
                messagebox.showinfo("선택", "수정할 북마크를 고르세요.", parent=win)
                return

            def done(nm, memo, shops):
                m["name"], m["memo"], m["shops"] = nm, memo, list(shops)
                self._save_state()
                refresh()
            self._mark_form("이름·메모 수정", m["name"], m.get("memo", ""), m["shops"], done, win)

        def delete():
            m = cur_mark()
            if m and messagebox.askyesno("삭제", f"북마크 '{m['name']}' 를 지울까요? (샵 자체는 그대로)", parent=win):
                self.marks.remove(m)
                self._save_state()
                refresh()

        def addcur():
            m = cur_mark()
            if not m:
                messagebox.showinfo("선택", "먼저 북마크를 고르세요.", parent=win)
                return
            if not self.sel:
                messagebox.showinfo("선택", "현재 선택된 샵이 없어요.", parent=win)
                return
            m["shops"] = list(dict.fromkeys(m["shops"] + self.sel))
            self._save_state()
            refresh()
            self.toast(f"🔖 '{m['name']}' 에 현재 선택을 더했어요 ({len(m['shops'])}개)", "ok")

        bar1 = ttk.Frame(f)
        bar1.pack(fill="x", before=bar)
        for t_, cmd in (("💾 새 북마크 (지금 선택으로 채워짐 · 샵은 직접 고쳐도 됨)", lambda: save_new(list(self.sel))), ("📥 지금 선택을 고른 북마크에 더하기", addcur)):
            ttk.Button(bar1, text=t_, command=cmd).pack(side="left", padx=(0, 4), pady=2)
        for t_, cmd in (("↩ 이 북마크로 선택 바꾸기", lambda: use(False, cur_mark)), ("➕ 이 북마크를 선택에 더하기", lambda: use(True, cur_mark)), ("✏ 이름·메모 수정", edit), ("🗑 삭제", delete)):
            ttk.Button(bar, text=t_, command=cmd).pack(side="left", padx=(0, 4), pady=2)
        ttk.Button(bar, text="닫기", command=win.destroy).pack(side="right")
        for t_, cmd in (("💾 이 묶음을 북마크로 저장", lambda: save_new(cur_run() or list(self.sel))), ("↩ 이 묶음으로 선택 바꾸기", lambda: use(False, cur_run)), ("➕ 이 묶음을 선택에 더하기", lambda: use(True, cur_run))):
            ttk.Button(bar2, text=t_, command=cmd).pack(side="left", padx=(0, 4))
        tr.bind("<Double-1>", lambda e: use(False, cur_run))
        tv.bind("<Double-1>", lambda e: use(False, cur_mark))
        tv.bind("<Return>", lambda e: use(False, cur_mark))
        win.bind("<Escape>", lambda e: win.destroy())
        tv.bind("<Delete>", lambda e: delete())
        tv.bind("<BackSpace>", lambda e: delete())
        refresh()
        self._center(win, None, (max(640, min(820, self.root.winfo_width() - 20)), max(520, min(640, self.root.winfo_height() - 40))))
        win.focus_force()

    def _remove_sel(self):
        self._snap()
        n0 = len(self.sel)
        for i in self.sel_tree.selection():
            sid = self.sel_tree.set(i, "id")
            if sid in self.sel:
                self.sel.remove(sid)
        self._render_sel()
        self.toast(f"🗑 {n0 - len(self.sel)}개 삭제했어요 (잘못 지웠으면 ↩ 되돌리기)", "info")

    def _clear_sel(self):
        self._snap()
        n0 = len(self.sel)
        self.sel.clear()
        self._render_sel()
        self.toast(f"🗑 {n0}개를 모두 비웠어요 (잘못 지웠으면 ↩ 되돌리기)", "info")

    def _render_sel(self):
        self.sel_tree.delete(*self.sel_tree.get_children())
        hold = A.load_hold()
        for s in self.sel:
            self.sel_tree.insert("", "end", values=(s, self.names.get(s, ""), "⏸ 업로드 보류" if s in hold else ""))
        self._pick_count()                 # 왼쪽 "작업 대상 N개"와 오른쪽 "N개 선택"이 같은 값을 보게 함
        if hasattr(self, "prev_row"):
            self._render_prev()
        if hasattr(self, "lbl_hint"):
            self._update_hint()
        self._save_state()

    def new_console(self):
        try:
            subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--sub"], start_new_session=True,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.toast("🪟 새 콘솔 창을 열었어요 — 지금 선택한 샵이 그대로 들어 있어요", "ok")
        except Exception as e:
            messagebox.showerror("새 콘솔 창", f"열지 못했어요: {e}")

    def _lock_chrome(self, a):
        """크롬을 쓰는 작업이면 다른 창이 쓰는 중인지 확인하고 자리를 잡는다. 못 잡으면 False."""
        if not a.chrome:
            return True
        try:
            if CHROME_LOCK.exists():
                pid, _, who = CHROME_LOCK.read_text().partition(" ")
                pid = int(pid)
                if pid != os.getpid():
                    try:
                        try:
                            os.kill(pid, 0)
                        except PermissionError:
                            pass   # 다른 사용자 프로세스여도 살아 있음
                        messagebox.showwarning("크롬 사용 중", f"다른 콘솔 창에서 크롬을 쓰는 작업('{who.strip()}')이 돌고 있어요.\n끝난 뒤에 실행해 주세요. (크롬 화면이 겹치면 둘 다 틀어져요)")
                        return False
                    except OSError:
                        pass   # 그 창이 이미 꺼졌으면 낡은 잠금
            CHROME_LOCK.parent.mkdir(parents=True, exist_ok=True)
            CHROME_LOCK.write_text(f"{os.getpid()} {a.label}")
            self._has_lock = True
        except Exception:
            pass
        return True

    def _unlock_chrome(self):
        if self._has_lock:
            self._has_lock = False
            try:
                CHROME_LOCK.unlink()
            except OSError:
                pass

    def _toggle_side(self, hide=None):
        """☰ — 왼쪽 샵 목록(선택 전 목록)을 접거나 폄"""
        hide = (not self.side_hidden) if hide is None else hide
        if hide == self.side_hidden:
            return
        if hide:
            self._pan.forget(self._left)
        else:
            self._pan.insert(0, self._left, weight=1)
            self._pan_w = 0
        self.side_hidden = hide
        self.btn_side.config(text="☰" if not hide else "☰ ▶")
        self._save_state()

    def _load_state(self):
        try:
            d = json.loads(STATE.read_text(encoding="utf-8"))
            self.sel = [s for s in d.get("sel", []) if isinstance(s, str) and s in self.names]
            self.runsets = [[s for s in x if s in self.names] for x in d.get("runsets", []) if isinstance(x, list)]
            self.marks = [{"name": str(m.get("name", "")), "memo": str(m.get("memo", "")), "at": str(m.get("at", "")),
                           "shops": [x for x in m.get("shops", []) if isinstance(x, str)]}
                          for m in d.get("marks", []) if isinstance(m, dict) and m.get("name")]
            self._render_sel()
            if d.get("side_hidden"):
                self._toggle_side(True)
        except Exception:
            pass

    def _save_state(self):
        if SUB:
            return
        try:
            STATE.write_text(json.dumps({"sel": self.sel, "runsets": self.runsets, "marks": self.marks, "side_hidden": self.side_hidden}, ensure_ascii=False), encoding="utf-8")
        except Exception:
            pass

    # ── 실행 ──────────────────────────────────────────────
    def ctx(self, shops, os_pick=None):
        return {"shops": list(shops), "os": os_pick or self.os_var.get(), "asset": self.asset_var.get(), "date": self.date_var.get().strip() or datetime.now().strftime("%Y%m%d")}

    def start(self, key, shops=None, from_rec=False, os_pick=None):
        a = self.actions[key]
        if os_pick and a.needs_os and not self.running:
            self.os_var.set(os_pick)       # 추천의 [Android]/[iOS] 버튼을 누르면 그 OS 를 고른 것으로 본다
        if self.running:
            messagebox.showwarning("실행 중", "이미 실행 중입니다. 끝나거나 [중지] 후 눌러 주세요.")
            return
        shops = list(shops if shops is not None else self.sel)
        if a.shops == "some" and not shops:
            messagebox.showinfo("샵 선택", "이 작업은 대상 샵이 필요합니다.\n왼쪽에서 선택하거나 아이디를 입력해 주세요.")
            return
        if a.needs_os and not self.os_var.get():
            messagebox.showinfo("OS 선택", "이 작업은 Android / iOS 중 어느 쪽인지 필요합니다.\n버튼 위의 [🤖 Android] [🍎 iOS] 중 하나를 먼저 눌러 주세요.")
            return
        if a.drive and not A.D.exists():
            messagebox.showerror("작업 폴더", f"작업 폴더가 없습니다.\n{A.D}\n⚙ 설정의 DATA_DIR 을 확인한 뒤 다시 눌러 주세요.")
            return
        ctx = self.ctx(shops)
        if a.ask:
            txt = self._ask_text(a, shops)
            if txt is None:
                return
            ctx["arg"] = txt
        steps = a.build(ctx)
        if not steps:
            messagebox.showinfo("입력", "입력된 내용이 없어서 실행할 게 없어요. 형식을 확인해 주세요.")
            return
        if not self._confirm(a, shops, steps):
            return
        if not self._lock_chrome(a):
            return
        self.cur_action, self.cur_shops, self.cur_steps = a, shops, steps
        self.an = E.Analyzer(shops)
        self._clear_recs("실행 중…")
        self.running, self.stop_req = True, False
        self.btn_stop.config(state="normal")
        self.t0 = time.time()
        self._last_out = time.time()
        self._need_input = False
        self._gx_next = []
        self._remember_run(shops)
        self.con.see("end")
        self.pbar.pack(side="right", padx=8)
        self.pbar.start(12)
        self._spin()
        threading.Thread(target=self._worker, args=(a, shops, steps), daemon=True).start()

    def cmd_text(self, key, shops=None, arg=None):
        """이 작업을 터미널에서 그대로 칠 수 있는 명령 문자열 (실행하지 않음). 샵·OS 가 필요한데 없으면 (None, 이유)."""
        a = self.actions[key]
        shops = list(shops if shops is not None else self.sel)
        if a.shops == "some" and not shops:
            return None, "이 작업은 대상 샵이 필요해요. 먼저 샵을 선택해 주세요."
        if a.needs_os and not self.os_var.get():
            return None, "Android / iOS 중 어느 쪽인지 먼저 눌러 주세요."
        ctx = self.ctx(shops)
        if a.ask:
            txt = arg if arg is not None else self._ask_text(a, shops)
            if txt is None:
                return None, ""
            ctx["arg"] = txt
        steps = a.build(ctx)
        if not steps:
            return None, "입력된 내용이 없어서 만들 명령이 없어요."
        lines = []
        for st in steps:
            pre = " ".join(f"{k}={shlex.quote(str(v))}" for k, v in st.env.items())
            cmd = (pre + " " if pre else "") + shlex.join([str(x) for x in st.argv])
            lines.append(f"cd {shlex.quote(str(st.cwd))} && {cmd}" if st.cwd else cmd)
        return "\n".join(lines), ""

    def copy_cmd(self, key):
        txt, why = self.cmd_text(key)
        if txt is None:
            if why:
                messagebox.showinfo("명령 복사", why)
            return
        self.root.clipboard_clear()
        self.root.clipboard_append(txt)
        n = txt.count("\n") + 1
        self.toast(f"⌨ 명령어를 복사했어요 ({n}줄) — 다른 터미널에 붙여넣으세요", "ok")

    def _ask_text(self, a, shops):
        """실행 전에 필요한 값을 받는 입력창 (한 줄 또는 여러 줄). Enter = 확인 · Shift+Enter = 줄바꿈 · Esc = 취소. 취소하면 None."""
        ask = a.ask
        w = tk.Toplevel(self.root)
        w.title(ask["title"])
        w.transient(self.root)
        lines = ask.get("lines", 1)
        w.geometry(f"640x{150 + 22 * lines}")
        f = ttk.Frame(w, padding=14)
        f.pack(fill="both", expand=True)
        ttk.Label(f, text=ask["help"], wraplength=600, justify="left").pack(anchor="w")
        t = tk.Text(f, height=lines, wrap="none", font=("Menlo", 12))
        t.pack(fill="both", expand=True, pady=8)
        t.insert("1.0", ask["prefill"](shops) if ask.get("prefill") else "")
        W.edit_keys(t, self.root)
        res = {"v": None}

        def ok(e=None):
            res["v"] = t.get("1.0", "end-1c").strip()
            w.destroy()
            return "break"
        t.bind("<Return>", ok)
        t.bind("<Shift-Return>", lambda e: (t.insert("insert", "\n"), "break")[1])
        w.bind("<Escape>", lambda e: w.destroy())
        row = ttk.Frame(f)
        row.pack(fill="x")
        ttk.Label(row, text="Enter = 확인 · Shift+Enter = 줄바꿈 · Esc = 취소", foreground="#6b7280").pack(side="left")
        ttk.Button(row, text="확인", command=ok).pack(side="right")
        ttk.Button(row, text="취소", command=w.destroy).pack(side="right", padx=6)
        self._center(w)
        t.focus_set()
        t.mark_set("insert", "end-1c")
        w.grab_set()
        self.root.wait_window(w)
        return res["v"] if res["v"] else None

    def _spin(self):
        """실행 중 표시: 돌아가는 아이콘 + 경과 시간. 출력이 한동안 없으면 '응답 기다리는 중' 으로 알려 줌."""
        if not self.running:
            return
        fr = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"
        self._spin_i = (self._spin_i + 1) % len(fr)
        el = int(time.time() - self.t0)
        quiet = int(time.time() - self._last_out)
        wait = f"  · 💤 {quiet}초째 출력 없음 (처리 중이거나 입력/확인을 기다리는 중)" if quiet >= 15 else ""
        if self._need_input and quiet >= 1:
            wait = ("  · 👉 터미널 창에서 입력하세요" if getattr(self, "_term_pid", None) else
                    "  · 👉 입력을 기다리는 중 — 아래 [↵ Enter] / [✅ y] / [❌ n] 을 누르세요")
        self.lbl_run.config(text=f"{fr[self._spin_i]} 실행 중: {self.cur_action.label}  {el // 60}:{el % 60:02d}{wait}", foreground="#047857" if not wait else "#b45309")
        self.root.after(120, self._spin)

    def _confirm(self, a, shops, steps):
        if a.risk == "read" and a.shops == "none":
            return True
        lines = [f"작업: {a.label}" + (f"   (OS: {self.os_var.get()})" if a.needs_os else "")]
        if shops and a.shops == "some":
            names = [f"  • {s}  ({self.names.get(s, '목록 외 ⚠')})" for s in shops[:12]]
            lines += [f"\n대상 {len(shops)}개:"] + names + ([f"  … 외 {len(shops) - 12}개"] if len(shops) > 12 else [])
            unk = [s for s in shops if s not in self.names]
            if unk:
                lines.append(f"\n⚠ 배포 가능 목록에 없는 아이디: {', '.join(unk)}")
            if len(shops) > a.batch_max:
                lines.append(f"\n⚠ 한 번에 {a.batch_max}개 이하를 권장합니다 (현재 {len(shops)}개).")
        strong = False
        held = {s: why for s, why in A.load_hold().items() if s in shops}
        if held and a.risk != "read":
            lines.append("")
            lines.append("⏸ 업로드 보류 샵이 선택에 들어 있어요:")
            lines += [f"   • {s} ({self.names.get(s, '')}): {why}" for s, why in held.items()]
            lines.append("   올리면 안 되는 샵입니다. 정말 진행할까요? (아니면 [아니오] 후 샵에서 빼 주세요)")
            strong = True
        if a.precheck and shops:
            extra, strong2 = a.precheck(shops)
            strong = strong or strong2
            if extra:
                lines.append("")
                lines += extra
        lines.append("\n실행할 명령:")
        lines += ["  " + st.shown() for st in steps]
        if a.chrome:
            lines.append("\n크롬 [보기 > 개발자 > Apple 이벤트의 JavaScript 허용] 이 켜져 있고, 해당 스토어에 로그인된 상태여야 합니다.")
        if a.warn:
            lines.append("\n" + a.warn)
        lines.append("\n⛔ 제출·게시·발송은 이 도구가 하지 않습니다.")
        if a.risk == "upload" or strong:
            return messagebox.askyesno("⛔ 확인", "\n".join(lines) + "\n\n정말 시작할까요?", icon="warning", default="no")
        return messagebox.askokcancel("실행 확인", "\n".join(lines), default="cancel")

    def _run_terminal(self, st, n):
        """한 단계를 터미널 새 창에서 실행. 출력은 로그 파일을 따라 읽어 콘솔에 보여 주고, 종료 코드는 파일로 받음."""
        d = LOGDIR / "term" / f"{datetime.now():%Y%m%d_%H%M%S}_{n}"
        d.mkdir(parents=True, exist_ok=True)
        log, rcf, pidf, sh = d / "out.log", d / "rc", d / "pid", d / "run.sh"
        env = dict(st.env)
        if "PATH" in self.env:
            env["PATH"] = self.env["PATH"]
        lines = ["#!/bin/zsh", f"echo $$ > {shlex.quote(str(pidf))}", f"cd {shlex.quote(str(st.cwd or os.getcwd()))}"]
        lines += [f"export {k}={shlex.quote(str(v))}" for k, v in env.items()]
        lines += [f"echo {shlex.quote('▶ ' + st.shown())}",
                  f"{' '.join(shlex.quote(x) for x in st.argv)} 2>&1 | tee {shlex.quote(str(log))}",
                  f"echo ${{pipestatus[1]}} > {shlex.quote(str(rcf))}",
                  "echo; echo '── 끝났어요. 이 창은 닫아도 돼요 ──'"]
        sh.write_text("\n".join(lines) + "\n", encoding="utf-8")
        log.touch()
        scr = f'tell application "Terminal"\nactivate\ndo script "zsh {shlex.quote(str(sh))}"\nend tell'
        try:
            subprocess.run(["osascript", "-e", scr], capture_output=True, text=True, timeout=20)
        except Exception as e:
            self.q.put(("out", f"❌ 터미널을 열지 못했어요: {e}\n"))
            return 127
        self.q.put(("out", "🖥 터미널 새 창에서 실행 중 — 입력(y/n·Enter)은 그 창에서 하세요. 출력은 여기에도 나와요.\n"))
        self._term_pid = pidf
        pos, dec = 0, codecs.getincrementaldecoder("utf-8")(errors="replace")
        while True:
            done = rcf.exists()
            try:
                with open(log, "rb") as f:
                    f.seek(pos)
                    chunk = f.read()
                    pos += len(chunk)
            except OSError:
                chunk = b""
            if chunk:
                self.q.put(("out", dec.decode(chunk)))
            if done:
                break
            time.sleep(0.25)
        self._term_pid = None
        try:
            return int(rcf.read_text().strip() or 1)
        except ValueError:
            return 1

    def _worker(self, a, shops, steps):
        rc_all = 0
        self.q.put(("head", f"\n{'═' * 70}\n▶ {datetime.now():%H:%M:%S}  {a.label}  — 대상 {len(shops)}개: {', '.join(shops) or '-'}\n"))
        for i, st in enumerate(steps, 1):
            self.q.put(("cmd", f"$ [{i}/{len(steps)}] {st.shown()}\n"))
            if self.term_var.get():
                rc = self._run_terminal(st, i)
                self.q.put(("out", f"· 종료 코드 {rc}\n"))
                if rc != 0 or self.stop_req:
                    rc_all = rc if rc != 0 else -15
                    break
                continue
            env = dict(self.env, **st.env)
            try:
                self.proc = subprocess.Popen(st.argv, cwd=st.cwd, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                             stderr=subprocess.STDOUT, start_new_session=True, bufsize=0)
            except Exception as e:
                self.q.put(("out", f"❌ 실행 실패: {e}\n"))
                rc_all = 127
                break
            dec = codecs.getincrementaldecoder("utf-8")(errors="replace")
            fd = self.proc.stdout.fileno()
            while True:
                try:
                    chunk = os.read(fd, 4096)
                except OSError:
                    break
                if not chunk:
                    break
                self.q.put(("out", dec.decode(chunk)))
            rc = self.proc.wait()
            self.q.put(("out", f"· 종료 코드 {rc}\n"))
            if rc != 0 or self.stop_req:
                rc_all = rc if rc != 0 else -15
                break
        self.proc = None
        self.q.put(("done", (rc_all,)))

    def stop(self):
        tp = getattr(self, "_term_pid", None)
        if tp and not self.proc:
            self.stop_req = True
            self.q.put(("out", "\n⏹ 중지 요청 — 터미널 창의 작업을 종료 중…\n"))
            try:
                pid = int(Path(tp).read_text().strip())
                subprocess.run(["pkill", "-TERM", "-P", str(pid)], timeout=10)
            except Exception:
                pass
            return
        if not self.proc:
            return
        self.stop_req = True
        p = self.proc
        self.q.put(("out", "\n⏹ 중지 요청 — 프로세스 그룹 종료 중…\n"))
        try:
            os.killpg(os.getpgid(p.pid), signal.SIGTERM)
        except Exception:
            pass

        def hard():
            time.sleep(3)
            if p.poll() is None:
                try:
                    os.killpg(os.getpgid(p.pid), signal.SIGKILL)
                except Exception:
                    pass
        threading.Thread(target=hard, daemon=True).start()

    def _auto_copy(self):
        try:
            t = self.con.get("sel.first", "sel.last")
        except tk.TclError:
            return
        if t.strip():
            self.root.clipboard_clear()
            self.root.clipboard_append(t)
            self.root.update_idletasks()
            self.toast(f"📋 복사했어요 ({len(t)}자)", "ok", 1400)

    def _copy_console(self):
        try:
            t = self.con.get("sel.first", "sel.last")
        except tk.TclError:
            t = self.con.get("1.0", "end-1c")
        self.root.clipboard_clear()
        self.root.clipboard_append(t)
        self.lbl_run.config(text=f"📋 복사했어요 ({len(t)}자)", foreground="#1d4ed8")

    # 입력줄에 쓴 글자: 실행 중이면 그 작업에 보내는 답(y/n/엔터), 실행 중이 아니면 '명령어'로 보고 콘솔에서 바로 실행(확인창 거침)
    _DENY = re.compile(r"\brm\b|\bsudo\b|git\s+push|\bdd\b|mkfs|>\s*/dev/|curl[^|]*\|\s*(ba)?sh|chmod\s+-R|\bkill\s+-9\s+1\b|\bshutdown\b|\breboot\b")

    def _run_typed(self, text):
        cmd = text.strip()
        if not cmd:
            return
        if self._DENY.search(cmd):
            messagebox.showwarning("막아 둔 명령", "삭제(rm)·sudo·git push 같은 되돌리기 어려운 명령은 이 입력줄에서 실행하지 않아요.\n필요하면 터미널에서 직접 실행해 주세요.\n\n" + cmd)
            return
        risky = bool(re.search(r"UPLOAD=1|ASSUME_YES=1|archive\.sh.*UPLOAD", cmd))
        step = A.Step(["bash", "-lc", cmd], cwd=str(A.REPO), display=cmd)
        key = "adhoc"
        self.actions[key] = A.Action(key, "도구", "직접 입력한 명령", "입력줄에 쓴 명령을 콘솔에서 실행", lambda c, st=step: [st],
                                     shops="none", risk="upload" if risky else "write", drive=False, warn="입력줄에 직접 쓴 명령입니다. 위 명령 그대로 실행돼요." + ("\n⛔ 업로드가 들어 있는 명령입니다." if risky else ""))
        self.in_var.set("")
        self.start(key, [])

    def _send(self, text):
        if not self.running:
            self._run_typed(text)
            return
        if not self.proc or self.proc.stdin is None:
            return
        try:
            self.proc.stdin.write((text + "\n").encode())
            self.proc.stdin.flush()
            self._append(f"↵ 입력: {text!r}\n", "dim")
            self._need_input = False
        except Exception as e:
            self._append(f"입력 실패: {e}\n", "warn")
        self.in_var.set("")

    # ── 출력 ──────────────────────────────────────────────
    def _poll(self):
        try:
            while True:
                kind, data = self.q.get_nowait()
                if kind == "out":
                    self._out(data)
                elif kind in ("head", "cmd"):
                    self._append(data, kind)
                    self._log(data)
                elif kind == "done":
                    self._finish(*data)
                elif kind == "env":
                    self._apply_env(*data)
        except queue.Empty:
            pass
        self.root.after(60, self._poll)

    PROMPT = re.compile(r"(\(y/n\)|\[y/N\]|\[Y/n\]|y/n|Enter|ENTER|엔터|계속하려면|누르세요)")

    def _out(self, text):
        self._last_out = time.time()
        last = [ln for ln in text.splitlines() if ln.strip()]
        self._need_input = bool(last and self.PROMPT.search(last[-1]) and not text.endswith("\n\n"))
        text = E.ANSI.sub("", text).replace("\r\n", "\n").replace("\r", "\n")
        if "@@next|" in text:      # 스크립트가 알려 주는 '다음에 누를 버튼' (예: 갤럭시 진단) → 추천 버튼으로
            keep = []
            for ln in text.splitlines(keepends=True):
                if ln.startswith("@@next|"):
                    _, k, why = (ln.rstrip("\n").split("|", 2) + ["", ""])[:3]
                    if k in self.actions and (k, why) not in self._gx_next:
                        self._gx_next.append((k, why))
                else:
                    keep.append(ln)
            text = "".join(keep)
        self._log(text)
        for part in text.splitlines(keepends=True):
            body = part.strip()
            tag = None
            if E.FAIL.search(E.ZERO_COUNT.sub("", body)) and body:
                tag = "fail"
            elif E.WARN.search(body):
                tag = "warn"
            elif E.OK.search(body):
                tag = "ok"
            self._append(part, tag)
        if getattr(self, "an", None):
            buf = getattr(self, "_buf", "") + text
            *lines, self._buf = buf.split("\n")
            for ln in lines:
                self.an.feed(ln)

    def _to_end(self):
        """콘솔을 맨 끝으로, 오른쪽 전체 화면도 맨 아래(콘솔·추천이 보이는 곳)로"""
        try:
            self.con.see("end")
            self.root.update_idletasks()
            self._oc.yview_moveto(1.0)
        except Exception:
            pass

    def _append(self, text, tag=None):
        at_end = self.con.yview()[1] > 0.97     # 내가 위로 스크롤해 읽는 중이면 끌어내리지 않음
        self.con.insert("end", text, tag) if tag else self.con.insert("end", text)
        n = int(self.con.index("end-1c").split(".")[0])
        if n > 6000:   # 너무 길어지면 앞부분을 지워 화면을 가볍게 (전체 기록은 logs/ 에 남음)
            self.con.delete("1.0", f"{n - 5000}.0")
        if at_end or tag in ("head", "cmd"):
            self.con.see("end")

    def _log(self, text):
        try:
            LOGDIR.mkdir(exist_ok=True)
            with open(LOGDIR / f"gui_{datetime.now():%Y%m%d}.txt", "a", encoding="utf-8") as f:
                f.write(text)
        except Exception:
            pass

    # ── 끝난 뒤: 요약 · 사유 · 다음 행동 ───────────────────
    def _finish(self, rc):
        if getattr(self, "_buf", ""):
            self.an.feed(self._buf)
            self._buf = ""
        a, an = self.cur_action, self.an
        secs = int(time.time() - self.t0)
        stopped = self.stop_req
        c = an.counts()
        lines = ["", "═" * 25 + " 요약 " + "═" * 25,
                 f"작업: {a.label}", "명령: " + "  →  ".join(st.shown() for st in self.cur_steps),
                 f"소요: {secs // 60}분 {secs % 60}초   종료: " + ("⏹ 중지됨" if stopped else ("정상" if rc == 0 else f"오류 코드 {rc}"))]
        if self.cur_shops and a.shops == "some":
            lines.append(f"✅ 성공 {c['ok']} · ⚠ 직접 확인 {c['warn']} · ❌ 실패 {c['fail']} · ❔ 판정 없음 {c[None]}   (총 {len(self.cur_shops)})")
        self._append("\n".join(lines) + "\n", "head")
        self._log("\n".join(lines) + "\n")
        if self.cur_shops and a.shops == "some":
            for s in self.cur_shops:
                r = an.res[s]
                st = r["status"]
                txt = f"  {E.ICON[st]} {s:<18}{self.names.get(s, '(목록 외)'):<14}{E.LABEL[st]}"
                if r["reason"]:
                    txt += f"  — 사유: {r['reason']}"
                self._append(txt + "\n", {"ok": "ok", "warn": "warn", "fail": "fail"}.get(st, "dim"))
                self._log(txt + "\n")
        if rc != 0 and not stopped and c["fail"] == 0:
            self._append(f"  ❌ 스크립트가 오류 코드 {rc} 로 끝남 — 위 출력의 마지막 줄들을 확인\n", "fail")
        if a.key in A.RESULT_DIRS and not stopped:
            self._append(f"📁 결과 파일 폴더: {A.RESULT_DIRS[a.key]}   ({A.RESULT_NOTE.get(a.key, '')})\n", "head")
        recs = E.suggest(a.key, an, rc, stopped)
        if not stopped:
            recs += [(why, k, []) for k, why in getattr(self, "_gx_next", [])]
        if rc != 0 and not stopped and c["fail"] == 0 and not recs:
            recs = [("오류로 끝남 — 같은 샵으로 다시 실행해 보고, 같으면 이 콘솔 출력을 Claude 에게 보여주기", a.key, self.cur_shops)]
        if a.key in A.RESULT_DIRS and not stopped:
            recs.append((f"📁 결과 파일이 저장된 폴더 열기 — {A.RESULT_NOTE.get(a.key, '')}", "open:deploy_dir", []))
        self._show_recs(recs)
        self.running = False
        self._unlock_chrome()
        self.btn_stop.config(state="disabled")
        self.pbar.stop()
        self.pbar.pack_forget()
        self._refresh_status()   # 작업이 끝나면 기록 파일이 바뀌었을 수 있으니 상태 열을 다시 읽음
        self._filter()
        done = ("⏹ 중지됨" if stopped else (f"✅ 끝남: {a.label}" if rc == 0 else f"❌ 오류로 끝남: {a.label}"))
        self.root.after(80, self._to_end)
        self.lbl_run.config(text=done + "   (실행 중인 작업 없음)", foreground="#1d4ed8" if rc == 0 and not stopped else "#b91c1c")

    def _preview(self, key, shops, os_pick=None):
        if key not in self.actions:
            return ""
        a = self.actions[key]
        if a.needs_os and not (os_pick or self.os_var.get()):
            return ""                      # OS 를 모르면 명령을 만들지 않는다 (빈 OS 인자 '' 가 들어가던 버그)
        try:
            return "  &&  ".join(st.shown() for st in a.build(self.ctx(shops, os_pick)))
        except Exception:
            return ""

    def _clear_recs(self, msg):
        for w in self.rec_inner.winfo_children():
            w.destroy()
        ttk.Label(self.rec_inner, text=msg, foreground="#6b7280").pack(anchor="w")

    def _os_choices(self, shops):
        """OS 가 정해지지 않았을 때 추천에 보여 줄 OS 목록. 대상 샵이 전부 안드만 배포 샵이면 Android 만."""
        only = getattr(self, "android_only", set()) or set()
        if shops and all(s in only for s in shops):
            return ["android"]
        return ["android", "ios"]

    def _expand_os(self, recs):
        """OS 가 필요한 추천 행동에 OS 를 붙인다: 이미 고른 OS 가 있으면 그 값, 없으면 Android / iOS 를 각각 한 줄로"""
        out = []
        for why, key, shops in recs:
            a = self.actions.get(key) if key and not key.startswith("open:") else None
            if a is None or not a.needs_os:
                out.append((why, key, shops, None))
            elif self.os_var.get():
                only = getattr(self, "android_only", set()) or set()
                pick = ST.pick_for_os(shops, self.os_var.get(), only) if shops else shops
                if shops and not pick:
                    continue
                out.append((ST.relabel_why(why, shops, pick), key, pick, self.os_var.get()))
            else:
                only = getattr(self, "android_only", set()) or set()
                for os_ in self._os_choices(shops):
                    pick = ST.pick_for_os(shops, os_, only)   # iOS 추천에는 안드만 배포 샵을 넣지 않는다 (목록의 iOS '생략'과 같은 기준)
                    if shops and not pick:
                        continue
                    out.append((f"{ST.relabel_why(why, shops, pick)}  [{'Android' if os_ == 'android' else 'iOS'}]", key, pick, os_))
        return out

    def _show_recs(self, recs):
        for w in self.rec_inner.winfo_children():
            w.destroy()
        if not recs:
            ttk.Label(self.rec_inner, text="추천할 다음 행동이 없습니다.", foreground="#6b7280").pack(anchor="w")
            return
        self._append("\n▶ 다음 행동 추천\n", "head")
        for n, (why, key, shops, os_pick) in enumerate(self._expand_os(recs), 1):
            is_open = bool(key) and key.startswith("open:")
            cmd = self._preview(key, shops, os_pick) if key and not is_open else ""
            self._append(f"  {n}) {why}\n" + (f"     $ {cmd}\n" if cmd else ""), "cmd")
            self._log(f"  {n}) {why}\n" + (f"     $ {cmd}\n" if cmd else ""))
            row = ttk.Frame(self.rec_inner)
            row.pack(fill="x", pady=2)
            if is_open:
                short = A.REF_SHORT.get(key[5:], A.REFS[key[5:]][0])
                ttk.Button(row, text=f"📂 {short} 열기", command=lambda k=key[5:]: self._open_ref(k)).pack(side="right", padx=2)
            elif key:
                ttk.Button(row, text="실행", width=5, command=lambda k=key, s=shops, o=os_pick: self.start(k, s, from_rec=True, os_pick=o)).pack(side="right")
                ttk.Button(row, text="복사", width=5, state=("normal" if cmd else "disabled"), command=lambda c=cmd: (self.root.clipboard_clear(), self.root.clipboard_append(c)) if c else None).pack(side="right", padx=3)
            ttk.Label(row, text=f"{n}) {why}", wraplength=520, justify="left").pack(side="left", fill="x", expand=True)

    def _close(self):
        if self.running and not messagebox.askyesno("종료", "실행 중입니다. 중지하고 종료할까요?"):
            return
        if self.running:
            self.stop()
        self._unlock_chrome()
        self._save_state()
        self.root.destroy()


def main():
    root = tk.Tk()
    app = App(root)
    if "--selftest" in sys.argv:
        root.after(1500, root.destroy)
    root.mainloop()
    if "--selftest" in sys.argv:
        print("selftest ok:", len(app.shops), "shops,", len(app.actions), "actions")


if __name__ == "__main__":
    main()
