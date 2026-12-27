"""浏览器兜底检索：在专用调试窗口里开后台标签，用真实的浏览器上下文检索并把结果读回来。
用法（独立测试）: python browser_search.py "站点名" "关键词"
"""
import json, re, sys, time, urllib.parse, urllib.request

import websocket

PORT = 9223

# 每个站的：入口页 / 结果锚点选择器 / 搜索框选择器
SITE_CFG = {
    "Anime-Sharing": {
        "entry": "https://www.anime-sharing.com/search/",
        "sel": ".contentRow-title a",
        "input": "input[name=keywords]",
        "pat": r"/threads/",
    },
    "绯月 KF": {
        "entry": "https://bbs.kfpromax.com/search.php",
        "sel": 'td[style*="text-align:left"] a[href*="read.php?tid="]',
        "input": "input[name=keyword]",
        "pat": r"read\.php\?tid=",
    },
}
GENERIC = {"sel": "a", "input": "input[name=keyword],input[name=q],input[name=wd],input[name=search]"}


def _api(path, method="GET"):
    req = urllib.request.Request("http://127.0.0.1:%d%s" % (PORT, path), method=method)
    return json.loads(urllib.request.urlopen(req, timeout=6).read())


def available():
    try:
        _api("/json/version")
        return True
    except Exception:
        return False


class Browser(object):
    def __init__(self):
        self.info = _api("/json/version")
        self.ws = websocket.create_connection(self.info["webSocketDebuggerUrl"],
                                              timeout=30, max_size=None)
        self.mid = 0

    def call(self, method, params=None):
        self.mid += 1
        mid = self.mid
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError(msg["error"])
                return msg.get("result", {})

    def new_tab(self, url):
        """后台开标签，不抢前台焦点"""
        r = self.call("Target.createTarget", {"url": url, "background": True})
        tid = r["targetId"]
        for _ in range(40):
            for t in _api("/json/list"):
                if t.get("id") == tid and t.get("webSocketDebuggerUrl"):
                    return tid, t["webSocketDebuggerUrl"]
            time.sleep(0.25)
        raise RuntimeError("标签页没起来")

    def close_tab(self, tid):
        try:
            self.call("Target.closeTarget", {"targetId": tid})
        except Exception:
            pass

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass


class Page(object):
    def __init__(self, ws_url):
        self.ws = websocket.create_connection(ws_url, timeout=30, max_size=None)
        self.mid = 0

    def call(self, method, params=None):
        self.mid += 1
        mid = self.mid
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        while True:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise RuntimeError(msg["error"])
                return msg.get("result", {})

    def js(self, expr):
        r = self.call("Runtime.evaluate",
                      {"expression": expr, "returnByValue": True, "awaitPromise": True})
        return r.get("result", {}).get("value")

    def ready(self):
        try:
            return self.js("document.readyState") == "complete"
        except Exception:
            return False

    def wait_idle(self, timeout=20):
        end = time.time() + timeout
        last, stable = None, 0
        while time.time() < end:
            if self.ready():
                try:
                    n = self.js("document.body?document.body.innerText.length:0") or 0
                except Exception:
                    n = 0
                if n == last:
                    stable += 1
                    if stable >= 2:
                        return True
                else:
                    last, stable = n, 0
            time.sleep(0.4)
        return False

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass


EXTRACT = """(function(sel, pat){
  var re = pat ? new RegExp(pat) : null;
  var out = [], seen = {};
  var as = document.querySelectorAll(sel || 'a');
  for (var i=0;i<as.length;i++){
    var a = as[i], t = (a.innerText||a.textContent||'').replace(/\\s+/g,' ').trim();
    var h = a.href || '';
    if (!h || t.length < 4) continue;
    if (re && !re.test(h)) continue;
    var k = h.split('#')[0];
    if (seen[k]) continue;
    seen[k] = 1;
    out.push({t: t, h: h, tt: a.title || ''});
    if (out.length >= 40) break;
  }
  return JSON.stringify(out);
})"""

SUBMIT = """(function(sel, q){
  var el = document.querySelector(sel);
  if (!el) return 'no-input';
  el.focus(); el.value = q;
  el.dispatchEvent(new Event('input', {bubbles:true}));
  el.dispatchEvent(new Event('change', {bubbles:true}));
  var f = el.form;
  if (f) {
    f.removeAttribute('target');   // 有些站 target=_blank，会开到新标签导致读不到
    var b = f.querySelector('input[type=submit],button[type=submit]');
    if (b) { b.click(); return 'clicked'; }
    f.submit(); return 'form-submit';
  }
  el.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', keyCode:13, bubbles:true}));
  return 'enter';
})"""


def wait_for_sel(pg, sel, timeout=22):
    """等结果锚点出现（页面渲染完不等于结果出来，得等 DOM 里真有节点）"""
    end = time.time() + timeout
    while time.time() < end:
        try:
            n = pg.js("document.querySelectorAll(%s).length" % json.dumps(sel))
            if n:
                return n
        except Exception:
            pass
        time.sleep(0.5)
    return 0


def search(name, q, extra_entry=None):
    """返回 [{'t':标题, 'h':链接}]；失败返回 None"""
    cfg = dict(SITE_CFG.get(name) or GENERIC)
    cfg["sel"] = cfg.get("sel") or "a"
    entry = extra_entry or cfg.get("entry")
    if not entry:
        return None
    br = Browser()
    tid = None
    pg = None
    try:
        tid, ws = br.new_tab(entry)
        pg = Page(ws)
        pg.wait_idle(20)
        items = json.loads(pg.js("%s(%s, %s)" % (
            EXTRACT, json.dumps(cfg["sel"]), json.dumps(cfg.get("pat") or ""))) or "[]")
        if not items:
            try:
                old = pg.js("location.href")
            except Exception:
                old = None
            st = pg.js("%s(%s, %s)" % (SUBMIT, json.dumps(cfg.get("input") or ""), json.dumps(q)))
            if st and not st.startswith("no-input"):
                quiet = False
                end = time.time() + 14
                markers = ("No results", "no results", "未找到", "没有找到", "暂无结果")
                while time.time() < end:
                    try:
                        if pg.js("location.href") != old:
                            break
                        if pg.js("document.querySelectorAll(%s).length" % json.dumps(cfg["sel"])):
                            break
                        txt = pg.js("(document.body?document.body.innerText:'').slice(0,2000)") or ""
                        if any(mk in txt for mk in markers):
                            quiet = True
                            break
                    except Exception:
                        pass
                    time.sleep(0.4)
                pg.wait_idle(20)
                if not quiet:
                    wait_for_sel(pg, cfg["sel"], 12)
                items = json.loads(pg.js("%s(%s, %s)" % (
                    EXTRACT, json.dumps(cfg["sel"]), json.dumps(cfg.get("pat") or ""))) or "[]")
        return items
    finally:
        if pg:
            pg.close()
        if tid:
            try:
                br.close_tab(tid)
            except Exception:
                pass
        br.close()


if __name__ == "__main__":
    name = sys.argv[1] if len(sys.argv) > 1 else "Anime-Sharing"
    q = sys.argv[2] if len(sys.argv) > 2 else "おさこい"
    res = search(name, q)
    print("可用:", available(), "| 条目:", 0 if res is None else len(res))
    for it in (res or [])[:10]:
        print("  ", it["h"][:80], "|", it["t"][:70])
