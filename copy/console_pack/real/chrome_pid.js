// chrome_pid.js — 크롬이 여러 개(블로그 자동화용 등) 떠 있어도 '평소 크롬' 한 곳만 정확히 조작 (JXA, 프로세스 id 로 지정)
//   osascript -l JavaScript chrome_pid.js <명령> [인자...]      환경변수 CHROME_PID=프로세스id (없으면 이름으로 붙음)
//   명령: sawin | frontwin | popups <패턴> | mainidx <호스트> | newtab <창id> <url> | tjs <창id> <탭id> <js>
//        pjs <창id> <js> <패턴> | closetab <창id> <탭id> | closewin <창id> | setbounds <창id> l t r b
//        settab <창id> <탭id> <url> | focustab <창id> <탭id> | newwin [기준창id] | tabinfo <창id> <탭id> | activetab <창id>
ObjC.import('stdlib');
function run(argv) {
  var pid = ''; try { pid = ObjC.unwrap($.getenv('CHROME_PID')) || ''; } catch (e) { pid = ''; }
  var app = pid ? Application(parseInt(pid, 10)) : Application('Google Chrome');
  var c = argv[0], a = argv.slice(1);
  var wins = function () { return app.windows(); };
  var win = function (id) { return app.windows.byId(parseInt(id, 10)); };
  var urls = function (w) { try { return w.tabs.url(); } catch (e) { return []; } };
  if (c === 'sawin') {   // 콘솔 탭이 있는 창 id
    var pats = (a[0] || 'appstoreconnect.apple.com|play.google.com').split('|');
    for (var w of wins()) for (var u of urls(w)) for (var p of pats) if (u.indexOf(p) >= 0) return String(w.id());
    return '';
  }
  if (c === 'newwin') {   // 새 창: 기준 창(a[0], 보통 SA 탭 창)을 맨 앞으로 올린 뒤 만들면 같은 프로필에 열림
    var ids = function () { try { return app.windows.id(); } catch (e) { return null; } };   // 한 번에 읽어 '잘못된 색인' 방지
    if (a[0]) { try { win(a[0]).index = 1; } catch (e) {} delay(0.5); }
    var before = ids() || [];
    try { app.windows.push(app.Window()); } catch (e) {}   // 창은 만들어졌는데 '잘못된 색인' 으로 예외가 나는 일이 있어 무시하고 아래에서 목록으로 확인
    for (var i = 0; i < 24; i++) {   // 새 창이 목록에 잡힐 때까지 최대 약 12초
      delay(0.5);
      var now = ids();
      if (!now) continue;
      for (var k = 0; k < now.length; k++) if (before.indexOf(now[k]) < 0) return String(now[k]);
    }
    return '';
  }
  if (c === 'tabinfo') {   // 창id 탭id → 주소
    return String(win(a[0]).tabs.byId(parseInt(a[1], 10)).url());
  }
  if (c === 'activetab') { return String(win(a[0]).activeTab().id()); }
  if (c === 'frontwin') { var ws = wins(); return ws.length ? String(ws[0].id()) : ''; }
  if (c === 'popups') {
    var r = [];
    for (var w of wins()) for (var u of urls(w)) if (u.indexOf(a[0]) >= 0) r.push(w.id());
    return r.join(' ') + (r.length ? ' ' : '');
  }
  if (c === 'mainidx') {
    var r = [];
    for (var w of wins()) { var ts = w.tabs(); for (var t of ts) { var u = t.url(); if (u.indexOf(a[0]) >= 0 && u.indexOf('/Main/Index') >= 0) r.push(w.id() + ':' + t.id()); } }
    return r.join(' ') + (r.length ? ' ' : '');
  }
  if (c === 'hosttabs') {   // 주소에 a[0] 이 들어간 모든 탭 → "창id:탭id ..."
    var r = [];
    for (var w of wins()) { var ts = w.tabs(); for (var t of ts) if (t.url().indexOf(a[0]) >= 0) r.push(w.id() + ':' + t.id()); }
    return r.join(' ') + (r.length ? ' ' : '');
  }
  if (c === 'findurl') {   // 주소에 a[0] 이 들어간 첫 탭 → "창id 전체주소"
    for (var w of wins()) { var ts = w.tabs(); for (var t of ts) { var u = t.url(); if (u.indexOf(a[0]) >= 0) return w.id() + ' ' + u; } }
    return '';
  }
  if (c === 'activejs') { var r = win(a[0]).activeTab().execute({ javascript: a[1] }); return r === undefined || r === null ? '' : String(r); }
  if (c === 'alltabs') {   // 모든 탭 → 줄마다 "창id\t탭id\t제목\t주소"
    var out = '';
    for (var w of wins()) { var ts = w.tabs(); for (var t of ts) out += w.id() + '\t' + t.id() + '\t' + t.title() + '\t' + t.url() + '\n'; }
    return out;
  }
  if (c === 'newtab') {
    var w = win(a[0]); var cur = w.activeTab().url();
    if (cur === 'chrome://newtab/' || cur === 'chrome://new-tab-page/' || cur === 'about:blank') { w.activeTab().url = a[1]; }
    else { w.tabs.push(app.Tab({ url: a[1] })); }
    return String(w.activeTab().id());
  }
  if (c === 'tjs') { var r = win(a[0]).tabs.byId(parseInt(a[1], 10)).execute({ javascript: a[2] }); return r === undefined || r === null ? '' : String(r); }
  if (c === 'pjs') {
    var w = win(a[0]), ts = w.tabs();
    for (var t of ts) if (t.url().indexOf(a[2]) >= 0) { var r = t.execute({ javascript: a[1] }); return r === undefined || r === null ? '' : String(r); }
    return 'nopopup';
  }
  if (c === 'closetab') { win(a[0]).tabs.byId(parseInt(a[1], 10)).close(); return ''; }
  if (c === 'closewin') { win(a[0]).close(); return ''; }
  if (c === 'setbounds') { var l = +a[1], t = +a[2], r = +a[3], b = +a[4]; win(a[0]).bounds = { x: l, y: t, width: r - l, height: b - t }; return ''; }
  if (c === 'settab') { win(a[0]).tabs.byId(parseInt(a[1], 10)).url = a[2]; return ''; }
  if (c === 'focustab') {
    var w = win(a[0]), ts = w.tabs();
    for (var i = 0; i < ts.length; i++) if (String(ts[i].id()) === String(a[1])) { w.activeTabIndex = i + 1; return ''; }
    return '';
  }
  return 'unknown command';
}
