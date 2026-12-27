#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
多站汉化补丁查找器  v2
- 可匿名站点: 直接检索出候选
- 需登录站点: 输出入口 URL，提示登录
- 相似推荐: 按 2DFan 品牌/标签 推同厂作品
- 自定义站点: 同目录 sites.json 自行增删

用法:
  python patch_finder.py ["游戏名"] [--similar]
"""

import sys, os, re, json, ssl, html, time, socket, subprocess, threading, urllib.request, urllib.parse
import html as html_lib
import requests
import urllib3
urllib3.disable_warnings()


class _SafeStream(object):
    """包装 stdout/stderr：宿主 exe 无控制台时句柄无效，写入抛 OSError，静默吞掉。"""
    def __init__(self, stream):
        self._stream = stream

    def write(self, data):
        try:
            return self._stream.write(data)
        except (OSError, ValueError, AttributeError):
            return len(data) if isinstance(data, str) else 0

    def flush(self):
        try:
            self._stream.flush()
        except (OSError, ValueError, AttributeError):
            pass

    def __getattr__(self, name):
        return getattr(self._stream, name)


def _attach_safe_stdio():
    for attr in ("stdout", "stderr"):
        st = getattr(sys, attr, None)
        if st is None:
            continue
        try:
            st.write("")
        except (OSError, ValueError, AttributeError):
            try:
                setattr(sys, attr, open(os.devnull, "w", encoding="utf-8", errors="ignore"))
            except OSError:
                setattr(sys, attr, _SafeStream(st))
        else:
            setattr(sys, attr, _SafeStream(st))


_attach_safe_stdio()

UA = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0")
TIMEOUT = 20
MAX_SUBJECTS = 5
HERE = os.path.dirname(os.path.abspath(__file__))
SESSION = None
COOKIE_FILES = []          # [(文件绝对路径, [域名...], 条数)]
_sp_last = [0.0]           # 南+ 搜索上次时间（它有 10 秒限流）


def new_session():
    s = requests.Session()
    # trust_env=False：不让 requests 自动用系统代理。
    # 原因：本程序自己管代理（工具栏「加速器」拉起的代理端口，配置在 proxy.json），
    # 而 requests 默认优先读系统代理设置 —— 机器上系统代理是 127.0.0.1:9876，
    # 那个代理软件在跑但隧道坏掉时（502 Bad Gateway）所有请求都会 ProxyError，
    # 结果「加速器」明明开着也用不上。这里改成完全由脚本决定走不走代理：
    # proxy_url_if_up() 会依次找 配置端口 -> 系统代理端口 -> 常用端口，
    # 找到就显式传 proxies，找不到就直连。
    s.trust_env = False
    s.headers.update({
        "User-Agent": UA,
        "Accept-Language": "zh-CN,zh;q=0.9,ja;q=0.8,en;q=0.7",
    })
    return s


def direct_session():
    """一个不读环境变量/系统代理的会话。

    requests 默认 trust_env=True，会自动使用系统代理。本机系统代理是 127.0.0.1:9876，
    代理软件在跑但隧道坏掉时（502 Bad Gateway）所有请求都会 ProxyError，
    连直连能通的目标也一起废掉。这里准备一个 trust_env=False 的备用会话，
    并把全局会话里的 cookie 复制过去，代理一坏就切它直连。
    """
    s = new_session()
    s.trust_env = False
    src = SESSION
    if src is not None:
        try:
            for c in src.cookies:
                s.cookies.set(c.name, c.value, domain=c.domain, path=c.path)
        except Exception:
            pass
    return s


def dom_related(a, b):
    a = (a or "").lstrip(".").lower()
    b = (b or "").lstrip(".").lower()
    if not a or not b:
        return False
    return a == b or a.endswith("." + b) or b.endswith("." + a)


# ---------- 代理客户端：需要时自动拉起，用完自动关掉（开关可关） ----------
PROXY_CFG_PATH = os.path.join(HERE, "proxy.json")
PROXY_PREV_PATH = os.path.join(os.environ.get("TEMP") or HERE, "patch_proxy_prev.json")
PROXY_DEFAULT = {
    "enabled": True,
    "exe": r"D:\白金vpn\Whale.exe",
    "args": [],
    "port": 10810,
    "wait_seconds": 15,
    "stop_when_done": True,
    "restore_system_proxy": True,
}


def load_proxy_cfg():
    cfg = dict(PROXY_DEFAULT)
    if os.path.exists(PROXY_CFG_PATH):
        try:
            with open(PROXY_CFG_PATH, encoding="utf-8") as f:
                cfg.update(json.load(f))
        except Exception:
            pass
    return cfg


def save_proxy_cfg(cfg):
    try:
        with open(PROXY_CFG_PATH, "w", encoding="utf-8") as f:
            json.dump(cfg, f, ensure_ascii=False, indent=1)
        return True
    except Exception:
        return False


def ensure_proxy_cfg_file():
    if not os.path.exists(PROXY_CFG_PATH):
        save_proxy_cfg(dict(PROXY_DEFAULT))
        return True
    return False


def _port_open(port, timeout=1.5):
    try:
        s = socket.create_connection(("127.0.0.1", int(port)), timeout=timeout)
        s.close()
        return True
    except Exception:
        return False


def _sys_proxy_get():
    try:
        import winreg
        k = winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                           r"Software\Microsoft\Windows\CurrentVersion\Internet Settings")
        return (winreg.QueryValueEx(k, "ProxyEnable")[0],
                winreg.QueryValueEx(k, "ProxyServer")[0])
    except Exception:
        return None


def _sys_proxy_set(enable, server=None):
    try:
        import winreg
        k = winreg.OpenKey(winreg.HKEY_CURRENT_USER,
                           r"Software\Microsoft\Windows\CurrentVersion\Internet Settings",
                           0, winreg.KEY_SET_VALUE)
        winreg.SetValueEx(k, "ProxyEnable", 0, winreg.REG_DWORD, int(enable))
        if server:
            winreg.SetValueEx(k, "ProxyServer", 0, winreg.REG_SZ, server)
        return True
    except Exception:
        return False


_SCHEME_CACHE = {}


def _proxy_scheme(port):
    """判断这个端口是 HTTP 代理还是 SOCKS5（Whale 的 10808 是 SOCKS5，10810 才是 HTTP）"""
    if port in _SCHEME_CACHE:
        return _SCHEME_CACHE[port]
    scheme = None
    try:
        s = socket.create_connection(("127.0.0.1", port), timeout=2)
        s.sendall(b"GET http://example.com/ HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n\r\n")
        data = s.recv(64) or b""
        s.close()
        if data.startswith(b"HTTP/"):
            scheme = "http"
    except Exception:
        pass
    if not scheme:
        try:
            s = socket.create_connection(("127.0.0.1", port), timeout=3)
            s.sendall(b"\x05\x01\x00")
            r = s.recv(2) or b""
            s.close()
            if r == b"\x05\x00":
                scheme = "socks5h"
        except Exception:
            pass
    _SCHEME_CACHE[port] = scheme
    return scheme


def proxy_url_if_up(max_age=None):
    """探测本地代理端口，返回代理 URL；没有可用端口返回 None。

    一次探测要挨个试端口（配置端口 -> 系统代理 -> 常用端口），本机实测 6 秒多；
    每个请求都探一遍的话，一次检索光探测就白扔掉几十秒，所以按进程缓存：
    探到有代理缓存久一点（代理一般一直开着），没探到缓存短一点（用户可能刚点开加速器）。
    """
    now = time.time()
    hit = _PROXY_CACHE.get("ts", 0.0)
    if now - hit < (max_age if max_age is not None
                   else (60.0 if _PROXY_CACHE.get("url") else 8.0)):
        return _PROXY_CACHE.get("url")
    p = _first_live_port()
    url = ("%s://127.0.0.1:%d" % (_proxy_scheme(p) or "http", p)) if p else None
    _PROXY_CACHE["ts"] = now
    _PROXY_CACHE["url"] = url
    return url


COMMON_PORTS = (10810, 7890, 10808, 10809, 7891, 1080, 2080, 8888, 8080, 3128)

# 代理探测结果缓存：探测一次要几秒，不能每个请求都探
_PROXY_CACHE = {"ts": 0.0, "url": None}


def _first_live_port(cfg=None, deep=False):
    """找一个真正在监听的本地代理端口；cfg 里填的优先，否则看系统代理，再扫常用端口"""
    cfg = cfg or load_proxy_cfg()
    try:
        p = int(cfg.get("port") or 0)
    except Exception:
        p = 0
    if p and _port_open(p, 0.6):
        return p
    sp = _sys_proxy_get()
    if sp and sp[1]:
        m = re.search(r":(\d{2,5})", str(sp[1]))
        if m and _port_open(int(m.group(1)), 0.6):
            return int(m.group(1))
    for c in COMMON_PORTS:
        if c != p and _port_open(c, 0.25):
            return c
    return 0


# 客户端共享状态：记“是不是我们拉起的、有几个任务正在用”，避免并发时开第二个
PROXY_STATE_PATH = os.path.join(HERE, "proxy_state.json")
PROXY_LOCK_PATH = os.path.join(HERE, "proxy_state.lock")


def _lock_file():
    try:
        f = open(PROXY_LOCK_PATH, "a+")
        if os.name == "nt":
            import msvcrt
            for _ in range(60):
                try:
                    msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
                    return f
                except Exception:
                    time.sleep(0.1)
        else:
            import fcntl
            for _ in range(60):
                try:
                    fcntl.flock(f.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                    return f
                except Exception:
                    time.sleep(0.1)
        f.close()
    except Exception:
        pass
    return None


def _unlock_file(fh):
    if not fh:
        return
    try:
        if os.name == "nt":
            import msvcrt
            msvcrt.locking(fh.fileno(), msvcrt.LK_UNLCK, 1)
        else:
            import fcntl
            fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
    except Exception:
        pass
    try:
        fh.close()
    except Exception:
        pass


def _load_state():
    try:
        with open(PROXY_STATE_PATH, encoding="utf-8") as f:
            d = json.load(f)
        return d if isinstance(d, dict) else {}
    except Exception:
        return {}


def _write_state(st):
    tmp = PROXY_STATE_PATH + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(st, f, ensure_ascii=False)
    os.replace(tmp, PROXY_STATE_PATH)


def _state_update(fn):
    """加锁读-改-写，返回改完的状态"""
    fh = _lock_file()
    try:
        st = _load_state()
        st = fn(st) or st
        _write_state(st)
        return st
    except Exception:
        return _load_state()
    finally:
        _unlock_file(fh)


def _try_claim(port, exe):
    """原子抢“谁去拉起客户端”。返回 'claimed' / 'waiting'"""
    fh = _lock_file()
    try:
        st = _load_state()
        if (st.get("owner") == "us" and st.get("starting")
                and (time.time() - float(st.get("since") or 0)) < 180):
            return "waiting"
        _write_state({"owner": "us", "port": port, "refs": 1, "starting": True,
                      "exe": exe, "since": time.time()})
        return "claimed"
    except Exception:
        return "claimed"
    finally:
        _unlock_file(fh)


def _clear_state():
    try:
        os.remove(PROXY_STATE_PATH)
    except Exception:
        pass


def _bump_refs(st):
    st["refs"] = int(st.get("refs") or 0) + 1
    return st


def _bump_and_ready(st):
    st = _bump_refs(st)
    st["starting"] = False
    return st


def _mark_ready(st):
    st["starting"] = False
    return st


def _drop_ref(st):
    st["refs"] = max(0, int(st.get("refs") or 0) - 1)
    return st


def _ready_on(port):
    def f(st):
        st["starting"] = False
        st["port"] = port
        return st
    return f


def ensure_proxy(verbose=True):
    """需要就拉起客户端。返回 token：'started'（本次拉起）/ 'shared'（复用已拉起的同一个）
    / False（没用到）。多个下载并发时共用同一个客户端，靠 proxy_state.json 记引用数。"""
    cfg = load_proxy_cfg()
    live = _first_live_port(cfg)
    port = live or int(cfg.get("port") or 10810)
    if live:
        # 端口已在监听：要么是我们之前拉起的（记一次引用），要么是用户自己开的（不碰）
        st = _load_state()
        if st.get("owner") == "us":
            st = _state_update(_bump_refs)
            if verbose:
                print("  [代理] 复用已开启的客户端（同时 %d 个任务在用）" % st["refs"])
            return "shared"
        return False
    if not cfg.get("enabled", True):
        if verbose:
            print("  [代理] 自动启停已关闭（proxy.json enabled=false），跳过")
        return False
    exe = cfg.get("exe") or ""
    if not exe or not os.path.exists(exe):
        if verbose:
            print("  [代理] proxy.json 里的客户端路径不存在: %s" % exe)
        return False

    # 抢“拉起权”：同一时刻只允许一个任务去开客户端，其余等它开好再共用
    verdict = _try_claim(port, exe)
    if verdict == "waiting":
        if verbose:
            print("  [代理] 另一个任务正在拉起客户端，等它")
        for _ in range(int(cfg.get("wait_seconds") or 15) * 2):
            time.sleep(0.5)
            if _first_live_port(cfg):
                _state_update(_bump_and_ready)
                return "shared"
        return False

    prev = _sys_proxy_get()
    if prev and cfg.get("restore_system_proxy", True):
        try:
            with open(PROXY_PREV_PATH, "w", encoding="utf-8") as f:
                json.dump({"enable": prev[0], "server": prev[1]}, f)
        except Exception:
            pass
    if verbose:
        print("  [代理] 拉起客户端: %s" % os.path.basename(exe))
    try:
        subprocess.Popen([exe] + list(cfg.get("args") or []),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except Exception as e:
        # WinError 740：客户端清单要求管理员，得走 UAC 弹窗
        if "740" in str(e) or cfg.get("elevate"):
            if verbose:
                print("  [代理] 需要管理员权限，弹 UAC")
            try:
                import ctypes
                params = " ".join('"%s"' % a if " " in str(a) else str(a)
                                  for a in (cfg.get("args") or []))
                r = ctypes.windll.shell32.ShellExecuteW(None, "runas", exe, params or None, None, 1)
                if r <= 32:
                    if verbose:
                        print("  [代理] UAC 被拒绝或启动失败（code=%s）" % r)
                    _clear_state()
                    return False
            except Exception as e2:
                if verbose:
                    print("  [代理] 提权启动失败: %s" % e2)
                _clear_state()
                return False
        else:
            if verbose:
                print("  [代理] 启动失败: %s" % e)
            _clear_state()
            return False
    wait = int(cfg.get("wait_seconds") or 15)
    for _ in range(wait * 2):
        time.sleep(0.5)
        live = _first_live_port(cfg)
        if live:
            if verbose:
                print("  [代理] 端口 %d 就绪" % live)
            _state_update(_ready_on(live))
            return "started"
    if verbose:
        print("  [代理] 等 %d 秒端口仍未就绪" % wait)
    _clear_state()
    return False


def release_proxy(token, verbose=True):
    """引用计数减一；只有当没有其它任务在用、且是我们拉起的，才关客户端"""
    if not token:
        return
    cfg = load_proxy_cfg()
    st = _load_state()
    try:
        port = int(st.get("port") or 0)
    except Exception:
        port = 0
    if not port:
        port = int(cfg.get("port") or 10810)
    if st.get("owner") != "us":
        return
    st = _state_update(_drop_ref)
    if st["refs"] > 0:
        if verbose:
            print("  [代理] 还有 %d 个任务在用，客户端保留" % st["refs"])
        return
    if not cfg.get("stop_when_done", True):
        if verbose:
            print("  [代理] stop_when_done=false，客户端保留继续运行")
        return
    img = os.path.basename(cfg.get("exe") or "")
    if not img:
        return
    _clear_state()
    try:
        subprocess.run(["taskkill", "/IM", img], capture_output=True, timeout=20)
    except Exception:
        pass
    for _ in range(12):
        time.sleep(0.5)
        if not _port_open(port):
            break
    else:
        # 客户端若是提权起的，普通 taskkill 会被拒，得再弹一次 UAC 强杀
        try:
            import ctypes
            cmd = os.environ.get("COMSPEC", "cmd.exe")
            ctypes.windll.shell32.ShellExecuteW(
                None, "runas", cmd, '/c taskkill /F /IM "%s"' % img, None, 0)
            if verbose:
                print("  [代理] 需要管理员权限才能关，已弹 UAC")
            time.sleep(4)
        except Exception:
            pass
    if cfg.get("restore_system_proxy", True) and os.path.exists(PROXY_PREV_PATH):
        try:
            with open(PROXY_PREV_PATH, encoding="utf-8") as f:
                prev = json.load(f)
            _sys_proxy_set(prev.get("enable", 0), prev.get("server"))
            if verbose:
                print("  [代理] 系统代理已还原为 enable=%s" % prev.get("enable", 0))
            os.remove(PROXY_PREV_PATH)
        except Exception:
            pass
    elif cfg.get("restore_system_proxy", True):
        _sys_proxy_set(0)
    if verbose:
        print("  [代理] 客户端已关闭")


# ---------- MEGA 公开链接下载（走 mega.py，经代理） ----------
def mega_download(link, outdir, name_hint=None, proxy=None, verbose=True):
    try:
        from mega import Mega
    except Exception as e:
        return None, "mega.py 不可用: %s" % e
    import glob, shutil, tempfile
    os.makedirs(outdir, exist_ok=True)
    keys = ("HTTP_PROXY", "HTTPS_PROXY", "http_proxy", "https_proxy")
    old = {k: os.environ.get(k) for k in keys}
    if proxy:
        for k in keys:
            os.environ[k] = proxy
    try:
        last = None
        info = {}
        for attempt in range(3):
            try:
                m = Mega()
                m.login_anonymous()
                try:
                    info = m.get_public_url_info(link) or {}
                except Exception:
                    info = {}
                return m.download_url(link, dest_path=outdir), None
            except PermissionError:
                # mega.py 在 Windows 上先下载到 %TEMP%\megapy_*，句柄没关就 rename，会 WinError 32
                cands = glob.glob(os.path.join(tempfile.gettempdir(), "megapy_*"))
                if not cands:
                    return None, "下载完成但临时文件不见了"
                src = max(cands, key=os.path.getmtime)
                ext = os.path.splitext(info.get("name") or "")[1] or ".bin"
                base = re.sub(r"[<>:\"/\\|?*\s]", "_", (name_hint or "mega_download").strip())[:80]
                dst = os.path.join(outdir, base + ext)
                if os.path.exists(dst):
                    os.remove(dst)
                shutil.move(src, dst)
                return dst, None
            except Exception as e:
                last = e
                if attempt < 2:
                    if verbose:
                        print("  [MEGA] 第 %d 次失败（%s），4 秒后重试" % (attempt + 1, type(e).__name__))
                    time.sleep(4)
        return None, "%s: %s" % (type(last).__name__, str(last)[:160])
    except Exception as e:
        return None, "%s: %s" % (type(e).__name__, str(e)[:160])
    finally:
        for k, v in old.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v


def load_all_cookies(explicit=None):
    """2DFan + sites.json 登记的 cookie_file 全装进同一个 Session，按域名各自生效"""
    global SESSION, COOKIE_FILES
    SESSION = new_session()
    files = []
    if explicit:
        files.append(os.path.abspath(explicit))
    else:
        p0 = os.path.join(HERE, "cookies_2dfan.json")
        if os.path.exists(p0):
            files.append(p0)
        for site in load_sites():
            cf = site.get("cookie_file")
            if not cf:
                continue
            p = cf if os.path.isabs(cf) else os.path.join(HERE, cf)
            if os.path.exists(p) and p not in files:
                files.append(p)
    loaded = []
    for p in files:
        try:
            with open(p, encoding="utf-8") as f:
                data = json.load(f)
        except Exception:
            continue
        doms = []
        for c in data:
            SESSION.cookies.set(c.get("name", ""), c.get("value", ""),
                                domain=c.get("domain"), path=c.get("path", "/"))
            if c.get("domain") and c["domain"] not in doms:
                doms.append(c["domain"])
        loaded.append((p, doms, len(data)))
    COOKIE_FILES = loaded
    return loaded


def set_cookies(path):
    return load_all_cookies(path)


def save_cookies():
    """按文件回写：每个 cookie 文件只写回自己域名下的那部分"""
    total = 0
    notes = []
    for path, doms, _cnt in COOKIE_FILES:
        if not doms:
            continue
        picked = []
        for c in SESSION.cookies:
            if any(dom_related(c.domain, d) for d in doms):
                picked.append({
                    "domain": c.domain,
                    "name": c.name,
                    "value": c.value,
                    "path": c.path,
                    "expirationDate": c.expires,
                    "httpOnly": bool(getattr(c, "_rest", {}).get("HttpOnly", False)),
                    "secure": bool(c.secure),
                    "session": c.expires is None,
                })
        if not picked:
            continue
        try:
            with open(path, "w", encoding="utf-8") as f:
                json.dump(picked, f, ensure_ascii=False, indent=1)
        except Exception:
            continue
        total += len(picked)
        notes.append("%s<-%d" % (os.path.basename(path), len(picked)))
    return total, notes


def _norm_cookie(c):
    """把一条 cookie 归一成程序内部 json 字段，缺字段补默认"""
    name = (c.get("name") or "").strip()
    value = c.get("value", "")
    domain = (c.get("domain") or "").strip()
    path = c.get("path") or "/"
    secure = bool(c.get("secure"))
    http_only = bool(c.get("httpOnly"))
    exp = c.get("expirationDate")
    if exp is None:
        exp = c.get("expires")
    try:
        exp = float(exp) if exp not in (None, "", 0) else None
    except (TypeError, ValueError):
        exp = None
    session = c.get("session")
    if session is None:
        session = exp is None or exp <= 0
    return {
        "domain": domain, "name": name, "value": value, "path": path,
        "expirationDate": exp, "httpOnly": http_only, "secure": secure,
        "session": bool(session),
    }


def _parse_cookie_text(text):
    """从文本识别 JSON 数组 / Netscape cookie.txt，返回归一化列表；识别不了抛 ValueError"""
    # 先试 JSON（兼容嵌套 {cookies: [...]} 结构）
    try:
        data = json.loads(text)
        if isinstance(data, dict):
            data = data.get("cookies") or data.get("cookie") or []
        if isinstance(data, list):
            out = [_norm_cookie(c) for c in data if isinstance(c, dict) and c.get("name")]
            if out:
                return out
    except Exception:
        pass
    # Netscape 格式：domain\tflag\tpath\tsecure\texpires\tname\tvalue
    out = []
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split("\t")
        if len(parts) < 7:
            parts = line.split()
        if len(parts) < 7:
            continue
        domain, _flag, cpath, secure, expires, name, value = parts[:7]
        try:
            exp = float(expires)
        except (TypeError, ValueError):
            exp = None
        out.append({
            "domain": domain, "name": name, "value": value, "path": cpath,
            "expirationDate": exp if exp and exp > 0 else None,
            "httpOnly": False, "secure": secure.strip().upper() == "TRUE",
            "session": not (exp and exp > 0),
        })
    if not out:
        raise ValueError("识别不了 cookie 格式（既不是 JSON 数组，也不是 Netscape cookie.txt）")
    return out


def parse_cookie_any(path):
    """识别 JSON 数组 / Netscape cookie.txt 文件，返回归一化 cookie 列表"""
    with open(path, "rb") as f:
        text = f.read().decode("utf-8", errors="replace")
    return _parse_cookie_text(text)


def serialize_cookies(cookies, fmt="json"):
    """把归一化 cookie 列表序列化为 json 字符串或 Netscape cookie.txt 文本"""
    if fmt == "netscape":
        lines = ["# Netscape HTTP Cookie File"]
        for c in cookies:
            domain = c.get("domain") or ""
            flag = "TRUE" if domain.startswith(".") else "FALSE"
            secure = "TRUE" if c.get("secure") else "FALSE"
            exp = c.get("expirationDate")
            try:
                exp = int(float(exp)) if exp else 0
            except (TypeError, ValueError):
                exp = 0
            lines.append("\t".join([domain, flag, c.get("path") or "/", secure,
                                    str(exp), c.get("name") or "", c.get("value") or ""]))
        return "\n".join(lines)
    return json.dumps(cookies, ensure_ascii=False, indent=1)


def export_cookie_from_site(name, fmt="json", out_path=None):
    """备份导出指定站点已存的 cookie。返回 (状态, 消息或文本)：ok / error"""
    sites = load_sites()
    site = next((s for s in sites if (s.get("name") or "").strip() == name.strip()), None)
    if not site:
        return "error", "错误: 没找到站点：%s" % name
    cf = (site.get("cookie_file") or "").strip()
    if not cf:
        return "error", "错误: 该站没有登记 cookie 文件"
    src = os.path.join(HERE, cf)
    if not os.path.exists(src):
        return "error", "错误: 该站还没有保存 cookie 文件（%s 不存在）" % cf
    try:
        with open(src, encoding="utf-8") as f:
            cookies = json.load(f)
    except Exception as e:
        return "error", "错误: 读不了 %s：%s" % (cf, e)
    cookies = [c for c in cookies if isinstance(c, dict) and c.get("name")]
    if not cookies:
        return "error", "错误: %s 里没有可用的 cookie" % cf
    text = serialize_cookies(cookies, fmt)
    if out_path:
        with open(out_path, "w", encoding="utf-8", newline="") as f:
            f.write(text)
        return "ok", "已导出 %d 条 -> %s" % (len(cookies), os.path.basename(out_path))
    return "ok", text


def import_cookie_to_site(name, src_path, overwrite=False):
    """把外部 cookie 文件导入到指定站点登记的 cookie_file。返回 (状态, 消息)：ok / exists / error"""
    sites = load_sites()
    site = next((s for s in sites if (s.get("name") or "").strip() == name.strip()), None)
    if not site:
        return "error", "没找到站点：%s" % name
    cf = (site.get("cookie_file") or "").strip()
    if not cf:
        return "error", "该站没有登记 cookie 文件（先在网站清单里填 cookie 文件名）"
    dst = os.path.join(HERE, cf)
    cookies = [c for c in parse_cookie_any(src_path) if c["name"]]
    if not cookies:
        return "error", "文件里没有可用的 cookie"
    if os.path.exists(dst) and not overwrite:
        try:
            with open(dst, encoding="utf-8") as f:
                n_old = len(json.load(f))
        except Exception:
            n_old = 0
        return "exists", "EXISTS: %s 已有 %d 条 cookie，是否覆盖？" % (cf, n_old)
    with open(dst, "w", encoding="utf-8") as f:
        json.dump(cookies, f, ensure_ascii=False, indent=1)
    return "ok", "已导入 %d 条 -> %s" % (len(cookies), cf)


# ========== 统一网络层：代理决策、重试、时限全部收敛在这一处 ==========
# 以前这六处各写一套（fetch / fetch_post / _vndb / s_2dfan / s_sp / mega_download），
# 异常类型、退避策略、是否直连兜底都不一致，还会出现「外层重试 × 内层重试」的乘法叠加。
# 现在只有 http_request 一个出口，别的函数只声明「要不要走代理」。

PROXY_ON = "on"      # 优先走探测到的代理；代理不可用/半坏时自动切直连兜底一次
PROXY_OFF = "off"    # 明确直连（国内站更快，也不该被坏代理拖死）

# 连接层错误：代理端口通着但隧道坏掉（502）、证书错、连不上、超时。
# 加上 InvalidSchema：代理协议不被支持（例如 SOCKS 代理但环境缺 PySocks）时，
# 也当成「代理不可用」降级直连，而不是把一个天书般的报错甩给用户。
CONN_ERRORS = (requests.exceptions.ProxyError,
                requests.exceptions.SSLError,
                requests.exceptions.ConnectionError,
                requests.exceptions.Timeout,
                requests.exceptions.InvalidSchema)
# 限流与临时故障：值得退避后重试
RETRY_STATUS = (429, 502, 503, 504)

# 直连兜底用的短超时：直连要么很快通（国内站），要么很快不通，不值得等满整个 timeout
DIRECT_TIMEOUT = 8


def http_request(method, url, *, data=None, json_body=None, headers=None,
                 proxy=PROXY_ON, timeout=None, tries=1, backoff=1.5,
                 allow_redirect=True, budget=None):
    """全程序唯一的 HTTP 出口。

    规则（别处不要再写重试循环）：
    1. 单个请求有总时限 budget（默认 timeout×2 + 4 秒），超出就不再重试；
    2. 连接类错误（连不上/证书错/超时）**不重复打同一条路**：
       代理这条路失败就切直连再试一次（短超时），直连再失败直接抛；
    3. 限流与临时故障（429/502/503/504）按 tries 退避重试，且不得越过总时限；
    4. 其它 HTTP 错误（404 之类）不重试。
    这样「代理降级」只会发生一次、不会递归，也不会有外层重试乘以内层重试。
    """
    timeout = timeout or TIMEOUT
    budget = budget if budget is not None else (timeout * 2 + 4)
    deadline = time.time() + budget
    use_proxy = (proxy != PROXY_OFF)
    purl = proxy_url_if_up() if use_proxy else None

    sess = SESSION or new_session()

    def _do(session, proxies, tmo):
        kw = {"timeout": tmo, "verify": False}
        if proxies:
            kw["proxies"] = {"http": proxies, "https": proxies}
        if method.upper() == "POST":
            return session.post(url, data=data, json=json_body, headers=headers,
                                allow_redirects=allow_redirect, **kw)
        return session.get(url, headers=headers, allow_redirects=allow_redirect, **kw)

    last = None
    for attempt in range(max(1, int(tries))):
        try:
            if purl:
                try:
                    r = _do(sess, purl, timeout)
                except CONN_ERRORS:
                    # 代理不可用或半坏：切直连兜底一次，只切这一次，不递归
                    r = _do(direct_session(), None, min(timeout, DIRECT_TIMEOUT))
            else:
                r = _do(sess, None, timeout)

            if r.status_code in RETRY_STATUS and attempt + 1 < max(1, int(tries)):
                # 限流/临时故障：退避后再试，但不许越过总时限
                left = deadline - time.time()
                if left <= 0:
                    break
                last = requests.exceptions.HTTPError("%d %s" % (r.status_code, r.reason))
                time.sleep(min(backoff * (attempt + 1), left))
                continue
            r.raise_for_status()
            return r
        except CONN_ERRORS as e:
            # 连接类错误：已经做过一次直连兜底（或本来就直连），不再重复
            last = e
            break
        except Exception:
            raise
    if last is None:
        last = requests.exceptions.HTTPError("请求失败: " + url)
    raise last


def _decode(r):
    """把响应解成文本。判定顺序：HTTP 头 charset → 页面 meta charset → 严格 utf-8 → 猜。

    别一上来就用 apparent_encoding：charset_normalizer 猜中日文页面时常猜成
    ptcp154 / cp1251 这类冷门编码，一猜中整页就变乱码（bgm.tv 栽在这：
    页面写着 charset=utf-8、内容是合法 utf-8，只因 HTTP 头没带 charset
    就被猜成 ptcp154，标题整列变成「гҒҠгҒ•…」）。
    另外 requests 对「text/html 且头里没 charset」默认按 ISO-8859-1 解，
    所以这里全程用 content 自己 decode，不碰 r.encoding。
    """
    ctype = (r.headers.get("content-type") or "").lower()
    enc = None
    m = re.search(r"charset=([\w-]+)", ctype)
    if m:
        enc = m.group(1)
    if not enc:
        # 很多站的 HTTP 头不带 charset，但页面自己声明了，那个更准
        head = r.content[:4096]
        m2 = re.search(rb"""charset=["']?\s*([\w-]+)""", head, re.I)
        if not m2:
            m2 = re.search(rb"""encoding=["']?\s*([\w-]+)""", head, re.I)
        if m2:
            enc = m2.group(1).decode("ascii", "ignore").strip().strip("\"'")
    if enc:
        try:
            return r.content.decode(enc, errors="replace")
        except LookupError:
            pass
    # 头和 meta 都没说：现代站点基本都是 utf-8，先严格试一把
    try:
        return r.content.decode("utf-8")
    except UnicodeDecodeError:
        pass
    if r.apparent_encoding:
        try:
            return r.content.decode(r.apparent_encoding, errors="replace")
        except LookupError:
            pass
    return r.content.decode("utf-8", errors="replace")


def fetch(url, allow_redirect=True, use_proxy=None):
    """use_proxy=None/True：优先走代理，代理路径失败自动切直连兜底一次。
    use_proxy=False：明确直连（国内站更快）。"""
    mode = PROXY_OFF if use_proxy is False else PROXY_ON
    r = http_request("GET", url, proxy=mode, allow_redirect=allow_redirect)
    return _decode(r)


def fetch_post(url, data, use_proxy=None, timeout=None, tries=1, backoff=1.5):
    mode = PROXY_OFF if use_proxy is False else PROXY_ON
    r = http_request("POST", url, data=data, proxy=mode, timeout=timeout,
                     tries=tries, backoff=backoff)
    return _decode(r)


# ---------- 登录态探活 ----------
def _json_of(url):
    try:
        return json.loads(fetch(url))
    except Exception:
        return None


def check_site(name):
    """返回 (True/False/None, 说明)。None 表示探不出来，不能判定为失效。"""
    try:
        if name.startswith("115"):
            d = _json_of("https://webapi.115.com/user/info")
            if d and d.get("state"):
                return True, str(d.get("data"))
            return False, "未登录"
        if name.startswith("百度网盘"):
            d = _json_of('https://pan.baidu.com/api/gettemplatevariable?fields=%5B%22username%22%5D')
            u = ((d or {}).get("result") or {}).get("username")
            if u:
                return True, u
            return False, "未登录"
        if name.startswith("南+"):
            h = fetch("https://www.south-plus.net/", use_proxy=True)
            if "退出" in h or "logout" in h.lower() or "登出" in h:
                return True, "已登录"
            if "登录" in h or "login" in h.lower():
                return False, "未登录"
            return None, "无探活:页面异常"
        if name.startswith("Anime-Sharing"):
            txt = fetch("https://www.anime-sharing.com/account/", use_proxy=True)
            if "Log out" in txt or "Your account" in txt:
                return True, "账号页可读"
            return False, "跳登录页"
        if name.startswith("绯月"):
            r = (SESSION or new_session()).get(
                "https://bbs.kfpromax.com/index.php", timeout=TIMEOUT,
                verify=False, allow_redirects=True)
            body = r.text
            if "退出" in body or "用户控制面板" in body:
                m = re.search(r"(?:欢迎您回来|您好)[，,\s]*([^\s<]{1,24})", body)
                return True, (m.group(1) if m else "已登录")
            return False, "首页仍是游客态"
        if name.startswith("2DFan"):
            txt = fetch("https://2dfan.com/downloads/12431", use_proxy=True)
            if "登录下载" in txt or "登录后查看" in txt:
                return False, "下载页要求登录"
            return True, "下载页可见"
    except Exception as e:
        return None, "探活失败:" + type(e).__name__
    return None, "无探活规则"


def check_tieba():
    try:
        d = _json_of("https://tieba.baidu.com/f/user/json_userinfo")
        data = (d or {}).get("data") or {}
        if (d or {}).get("no") == 0 and (data.get("session_id") or data.get("user_name")):
            return True, (data.get("user_name") or "贴吧已登录")
        return False, "未登录"
    except Exception as e:
        return None, "探活失败:" + type(e).__name__


def subject_downloads(sid):
    """一个作品页下的下载条目（本体 / 补丁 / 存档混排）。只列清单，不下载、不扣积分。"""
    sid = str(sid).strip()
    url = "https://2dfan.com/subjects/%s/downloads" % sid
    try:
        html = fetch(url, use_proxy=True)
    except requests.exceptions.ProxyError:
        # 代理没通 / 隧道坏：说清楚原因，别让上层显示成「没有可下载条目」
        return [row("2DFan", "(连不上 2DFan：代理没通或隧道坏了，先点工具栏「加速器」)",
                    url, status="error:ProxyError")]
    except Exception as e:
        return [row("2DFan", "(抓取作品页失败：" + type(e).__name__ + ")",
                    url, status="error:" + type(e).__name__)]
    rows, seen = [], set()
    hits = list(re.finditer(r'href="/downloads/(\d+)"[^>]*>\s*([^<]{1,160})', html))
    for idx, m in enumerate(hits):
        did, t = m.group(1), re.sub(r"\s+", " ", m.group(2)).strip()
        if not t or did in seen:
            continue
        seen.add(did)
        end = hits[idx + 1].start() if idx + 1 < len(hits) else m.start() + 3000
        win = html[m.start():end]
        ms = re.search(r'download-card-size[^>]*>([^<]+)<', win)
        md = re.search(r'datetime="([0-9]{4}-[0-9]{2}-[0-9]{2})', win)
        rows.append(row("2DFan", t, "https://2dfan.com/downloads/" + did, guess_type(t),
                        "可点开", size=(ms.group(1).strip() if ms else "-"),
                        date=(md.group(1) if md else "-"), sid=sid))
    return rows


def gg_search(q, limit=8):
    """GGBases：本体（BT / 磁力仓库）。必须走加速器。"""
    url = "https://www.ggbases.com/search.so?title=" + urllib.parse.quote(q) + "&p=0&advanced=0"
    try:
        html = fetch(url, use_proxy=True)
    except Exception:
        return [], url
    out, seen = [], set()
    for m in re.finditer(
            r'href="(?:https?:)?//www\.ggbases\.com/view\.so\?id=(\d+)"[^>]*>(.*?)</a>', html, re.S):
        gid, raw = m.group(1), m.group(2)
        if gid in seen:
            continue
        t = re.sub("<[^>]+>", "", raw)
        t = html_lib.unescape(t)
        t = re.sub(r"\s+", " ", t).strip()
        if not t:
            continue
        seen.add(gid)
        md = re.search(r"\[(\d{6})\]", t)
        date = "-"
        if md:
            d = md.group(1)
            date = "20%s-%s-%s" % (d[:2], d[2:4], d[4:6])
        out.append(row("GGBases", t, "https://www.ggbases.com/view.so?id=" + gid, "本体",
                       "BT/磁力", size="-", date=date, sid=gid))
        if len(out) >= limit:
            break
    return out, url


def guess_type(t):
    if re.search(r"Deepseek|DeepSeek|GPT|Claude|Gemini|AI翻译|AI機翻|机翻", t, re.I):
        return "AI翻译"
    if re.search(r"翻译补丁|汉化补丁", t):
        return "翻译补丁"
    if re.search(r"汉化|中文|简体|繁体", t):
        return "汉化"
    if re.search(r"修正", t):
        return "修正"
    if re.search(r"存档|セーブ", t):
        return "存档"
    if re.search(r"免认证|免DVD|免ID|免验证", t):
        return "免认证"
    return "其他"


def row(site, title, link, typ="-", status="", size="-", date="-", sid="", sub="", cover=""):
    return dict(site=site, title=title, link=link, typ=typ,
                status=status, size=size, date=date, sid=sid, sub=sub, cover=cover)


_LOGIN_CACHE = {}


def login_ok(name):
    """带缓存的登录态判断：True/False/None"""
    if name not in _LOGIN_CACHE:
        if name == "贴吧":
            _LOGIN_CACHE[name] = check_tieba()
        else:
            _LOGIN_CACHE[name] = check_site(name)
    return _LOGIN_CACHE[name][0]


# ---------- 2DFan ----------
def s_2dfan(q, max_sub=None):
    rows = []
    url = "https://2dfan.com/search?keyword=" + urllib.parse.quote(q)
    try:
        # 429 限流由统一出口退避重试（tries=3, backoff=6 秒），连接类错误自动切直连兜底一次
        r = http_request("GET", url, proxy=PROXY_ON, tries=3, backoff=6)
        html = _decode(r)
    except Exception as e:
        return [row("2DFan", "(访问失败)", url, status="error:" + type(e).__name__)]
    subjects = []
    for href, title in re.findall(r'href="(/subjects/\d+)"[^>]*>\s*([^<]{0,100})', html):
        title = title.strip()
        if not title:
            continue
        if (href, title) not in subjects:
            subjects.append((href, title))
    ok_dl = 0
    for href, sub_title in subjects[:(max_sub or MAX_SUBJECTS)]:
        sid = href.rsplit("/", 1)[-1]
        try:
            dl = fetch("https://2dfan.com" + href + "/downloads", use_proxy=True)
            ok_dl += 1
        except Exception:
            continue
        # 下载页顶部就有这部游戏的封面，顺手带出来给界面显示
        mc = re.search(r'subject-card-cover[^>]*src="([^"]+)"', dl)
        cover = mc.group(1) if mc else ""
        # 下载列表页卡片自带 大小/日期，按相邻 href 切窗口取，不用逐条抓下载页
        hits = list(re.finditer(r'href="/downloads/(\d+)"[^>]*>\s*([^<]{1,160})', dl))
        for idx, m in enumerate(hits):
            did, t = m.group(1), re.sub(r"\s+", " ", m.group(2)).strip()
            if not t:
                continue
            end = hits[idx + 1].start() if idx + 1 < len(hits) else m.start() + 3000
            win = dl[m.start():end]
            ms = re.search(r'download-card-size[^>]*>([^<]+)<', win)
            md = re.search(r'datetime="([0-9]{4}-[0-9]{2}-[0-9]{2})', win)
            rows.append(row("2DFan", t, "https://2dfan.com/downloads/" + did,
                            guess_type(t),
                            "已登录(可下载)" if login_ok("2DFan")
                            else ("需登录" if login_ok("2DFan") is False else "状态未知"),
                            size=(ms.group(1).strip() if ms else "-"),
                            date=(md.group(1) if md else "-"),
                            sid=sid, sub=sub_title, cover=cover))
    # 一条下载都没抓到，但明明有游戏条目 —— 是下载页被拦了，不能当成"没有补丁"
    if subjects and ok_dl == 0:
        return [row("2DFan", "(下载列表打不开)", url, status="error:DownloadsBlocked")]
    return rows


def get_brand(sid):
    """从游戏页抓 品牌 的 tag 名"""
    try:
        html = fetch("https://2dfan.com/subjects/%s" % sid, use_proxy=True)
    except Exception:
        return None
    m = re.search(r"品牌[\s\S]{0,300}?href=\"/tags/([^\"]+)\"", html)
    if m:
        return urllib.parse.unquote(m.group(1))
    return None


def similar_brand(brand, exclude_sid):
    """同品牌作品"""
    if not brand:
        return []
    url = "https://2dfan.com/tags/" + urllib.parse.quote(brand)
    try:
        html = fetch(url, use_proxy=True)
    except Exception:
        return []
    out, seen = [], set()
    for href, title in re.findall(r'href="(/subjects/\d+)"[^>]*>\s*([^<]{2,80})', html):
        title = title.strip()
        if not title:
            continue
        sid = href.rsplit("/", 1)[-1]
        if sid == exclude_sid or sid in seen:
            continue
        seen.add(sid)
        out.append(row("2DFan(同品牌:%s)" % brand, title,
                       "https://2dfan.com" + href, "同品牌作品", "可点进查补丁", sid=sid))
    return out[:10]


def get_tags(sid):
    """游戏页挂的标签（品牌、系列、题材等）"""
    try:
        html = fetch("https://2dfan.com/subjects/%s" % sid)
    except Exception:
        return []
    names = []
    for m in re.finditer(r'href="/tags/([^"]+)"', html):
        n = urllib.parse.unquote(m.group(1)).strip()
        if n and n not in names:
            names.append(n)
    return names


def similar_tag(sid, exclude_sids, brand=None, limit=8):
    """同标签作品（换个角度看相似，品牌之外还有系列/题材）"""
    skip = {"AI翻译", "ai翻译", "人工汉化", "机翻", "汉化", "汉化补丁", "存档", "免DVD", "免认证"}
    # 这些是“体裁大类”，几乎每个同类型游戏都挂，拿来推荐等于没推荐
    broad = {"rpg", "slg", "adv", "avg", "act", "sim", "stg", "ftg", "rts",
             "恋爱", "校园", "日常", "奇幻", "悬疑", "搞笑", "纯爱", "后宫",
             "ntr", "三角关系", "青梅竹马", "拔作", "凌辱"}
    alltags = [t for t in get_tags(sid) if t and t != brand and t not in skip]
    # 标签目录里的作品数：>=100 的基本是主流类型（RPG / 人妻 / 触手…），
    # 没到这个量的多半是画师、声优、系列名 —— 拿它们推“同题材”只会一直推同一批小作坊作品
    try:
        idx = {t["name"]: t["count"] for t in tags_index()}
    except Exception:
        idx = {}
    narrow = [t for t in alltags if t.lower() not in broad]
    # 标签目录里的作品数决定这个标签算“类型”还是“画师 / 声优 / 系列名”。
    # 作品页给小写 adv、目录里是大写 ADV，所以统一按小写查。
    idx_l = {}
    for t in idx.items():
        idx_l[str(t[0]).lower()] = t[1]

    def cnt(t):
        return idx_l.get(t.lower(), 0)

    # 100 部以上才算类型；ADV 是全站最大类（1.4 万部），挂它等于没筛
    main_tags = [t for t in alltags if cnt(t) >= 100 and t.lower() not in ("adv", "avg")]
    main_tags.sort(key=cnt)          # 越具体的类型越靠前（三角关系 149 排在 恋爱 2841 前）
    staff_tags = [t for t in narrow if cnt(t) < 100]
    tags = (main_tags[:2] + staff_tags)[:3]
    out, seen = [], set(s for s in (exclude_sids or []) if s)
    for tag in tags:
        is_main = cnt(tag) >= 100
        # 类型页动辄几千部，按评分取头部几条；画师页就按默认顺序
        u = "https://2dfan.com/tags/" + urllib.parse.quote(tag) + ("?order=score" if is_main else "")
        try:
            h = fetch(u)
        except Exception:
            continue
        hits = re.findall(r'href="(/subjects/\d+)"[^>]*>\s*([^<]{2,80})', h)
        if (not is_main) and len(hits) > 150:      # 画师 / 声优页太大说明标签太泛，跳过
            continue
        kind = "同题材" if is_main else "同标签"
        per = 2 if is_main else 3
        got = 0
        for href, title in hits:
            t, s = title.strip(), href.rsplit("/", 1)[-1]
            if not t or s in seen:
                continue
            seen.add(s)
            out.append(row("2DFan(%s:%s)" % (kind, tag), t, "https://2dfan.com" + href,
                           "同标签作品", "可点进查补丁", sid=s))
            got += 1
            if got >= per:         # 单个标签限量，避免一个标签刷满
                break
            if len(out) >= limit:
                return out
        if len(out) >= limit:
            return out
    return out


def discover_games(q, limit=40):
    """以某个游戏为起点，找同品牌 / 同题材的其它作品（只查 2DFan，不碰补丁表）"""
    url = "https://2dfan.com/search?keyword=" + urllib.parse.quote(q)
    try:
        html = fetch(url, use_proxy=True)
    except Exception as e:
        print("2DFan 搜索失败: %s" % type(e).__name__)
        return [], []
    subs = []
    for href, title in re.findall(r'href="(/subjects/\d+)"[^>]*>\s*([^<]{1,100})', html):
        title = title.strip()
        if not title:
            continue
        if (href, title) not in subs:
            subs.append((href, title))
    # 只认搜索命中的第一个作品：第 2、3 个通常是别的游戏，会把推荐带偏
    seeds = [(h.rsplit("/", 1)[-1], t) for h, t in subs[:1]]
    if not seeds:
        print("2DFan 上没搜到「%s」这个作品。" % q)
        return [], []

    seed_sids = [s for s, _t in seeds]
    out, seen = [], set(seed_sids)
    for sid, title in seeds:
        brand = get_brand(sid)
        print("起点: %s（sid %s%s）" % (title[:40], sid, "，品牌 " + brand if brand else ""))
        for r in similar_brand(brand, sid):
            if r.get("sid") in seen:
                continue
            seen.add(r.get("sid"))
            out.append(r)
        have = seed_sids + [x.get("sid") for x in out if x.get("sid")]
        for r in similar_tag(sid, have, brand):
            if r.get("sid") in seen:
                continue
            seen.add(r.get("sid"))
            out.append(r)
        if len(out) >= limit:
            break
    return out, seeds


# ---------- 多源找游戏：2DFan 目录 / VNDB 结构化库 / GGBases 本体仓库 ----------
VNDB_API = "https://api.vndb.org/kana"


def _vndb(path, body, timeout=10, tries=2):
    """VNDB 接口。重试与代理降级都交给统一出口，不再在这里另写一套循环。"""
    r = http_request("POST", VNDB_API + path, json_body=body, timeout=timeout,
                     tries=tries, backoff=0.8, proxy=PROXY_ON,
                     headers={"Content-Type": "application/json"})
    return r.json()


def _vndb_row(v, rel):
    t = v.get("title") or ""
    alt = v.get("alttitle") or ""
    if alt and alt != t:
        t = t + "  /  " + alt
    bits = []
    if v.get("released"):
        bits.append(str(v["released"]))
    if v.get("rating"):
        bits.append("评分 %.1f" % float(v["rating"]))
    if v.get("votecount"):
        bits.append("%d 票" % int(v["votecount"]))
    return dict(site="VNDB", rel=rel, title=t,
                link="https://vndb.org/" + str(v.get("id")),
                sid=str(v.get("id") or ""), date=str(v.get("released") or "-"),
                note=" · ".join(bits))


def vndb_similar(q, per=6):
    """VNDB：同开发商 + 按头部标签的同题材。免登录、接口结构化（要过加速器）。"""
    try:
        d = _vndb("/vn", {"filters": ["search", "=", q],
                          "fields": "id,title,alttitle,released,rating,"
                                    "developers.id,developers.name,"
                                    "tags.id,tags.name,tags.rating,tags.category,tags.spoiler",
                          "results": 3, "sort": "searchrank"})
    except Exception as e:
        print("VNDB 搜索失败: %s" % type(e).__name__)
        return [], None
    res = d.get("results") or []
    if not res:
        print("VNDB 上没搜到「%s」。" % q)
        return [], None
    seed = res[0]
    print("VNDB 起点: %s（%s）" % ((seed.get("title") or "")[:44], seed.get("id")))

    def q_rows(filt, rel, sort, n):
        try:
            dd = _vndb("/vn", {"filters": filt,
                               "fields": "id,title,alttitle,released,rating,votecount",
                               "results": n, "sort": sort, "reverse": True})
        except Exception as e:
            print("  VNDB「%s」查询失败: %s" % (rel, type(e).__name__))
            return rel, []
        return rel, list(dd.get("results") or [])

    # 同厂查询和两个同题材查询互不依赖，并发跑。
    # VNDB 接口从国内直连很慢（15 秒超时 + 重试），串行三次就是一分半。
    jobs = []
    if seed.get("developers"):
        dv = seed["developers"][0]
        jobs.append((["and", ["developer", "=", ["id", "=", dv["id"]]],
                      ["id", "!=", seed["id"]]],
                     "同厂 · " + dv["name"], "released", per))
    tags = [t for t in (seed.get("tags") or [])
            if not t.get("spoiler") and t.get("category") != "tech"]
    tags.sort(key=lambda x: -(x.get("rating") or 0))
    got = 0
    for t in tags:
        if got >= 2 or (t.get("rating") or 0) < 2.0:
            break
        # 按发售日降序取：VNDB 的巨型标签（幼驯染、年上）里全是人尽皆知的老经典，
        # 按热度排出来对“发现新游戏”没用；按新的来才补得到冷门
        jobs.append((["and", ["tag", "=", [t["id"], 0, 1.8]], ["id", "!=", seed["id"]]],
                     "同题材 · " + t["name"], "released", 4))
        got += 1

    _box = [None] * len(jobs)

    def _vwork(idx, job):
        _box[idx] = q_rows(*job)

    _vths = []
    for i, job in enumerate(jobs):
        _t = threading.Thread(target=_vwork, args=(i, job))
        _t.daemon = True
        _t.start()
        _vths.append(_t)
    for _t in _vths:
        _t.join()

    out, seen = [], {seed.get("id")}
    for item in _box:
        if not item:
            continue
        rel, vs = item
        for v in vs:
            if v.get("id") in seen:
                continue
            seen.add(v.get("id"))
            out.append(_vndb_row(v, rel))
    return out, seed


def gg_by_brand(brand, q, per=8):
    """GGBases 是本体仓库：按厂牌名搜，再用标题里的 [厂牌] 标记过滤 —— 拿到的是真能下的同厂本体"""
    if not proxy_url_if_up():
        print("GGBases 跳过：加速器没起来。")
        return []
    key = re.sub(r"[（(].*?[)）]", "", brand or "").strip()
    base = re.split(r"[～~]", q)[0].strip()
    rows, _u = gg_search(key or q, per + 8)
    out = []
    for r in rows:
        t = r.get("title") or ""
        if key and ("[" + key) in t:
            rr = dict(r)
            # 起点自己那一作的各个压制版 vs 同厂别的作品，别混成一句“同厂”
            rr["rel"] = "本作本体" if (base and base in t) else ("同厂 · " + key)
            rr["note"] = "BT/磁力"
            out.append(rr)
    if not out:
        # 中文译名和 GGBases 的日文原名对不上时就退回按名字搜
        rows2, _u2 = gg_search(q, per)
        for r in rows2:
            rr = dict(r)
            rr["rel"] = "本体 · 同名"
            rr["note"] = "BT/磁力"
            out.append(rr)
    return out[:per]


def brand_of(q):
    """只要 2DFan 上的厂牌名：一次搜索 + 一次作品页，比整轮 discover_games 快得多"""
    try:
        html = fetch("https://2dfan.com/search?keyword=" + urllib.parse.quote(q), use_proxy=True)
    except Exception:
        return "", ""
    m = re.search(r'href="/subjects/(\d+)"', html)
    if not m:
        return "", ""
    return m.group(1), get_brand(m.group(1))


def run_sites_parallel(sites, q, cap=16):
    """并发跑多个站点的检索。

    串行时总耗时 = 各站耗时之和：站点表里有 13 个站，其中 8 个要加速器；
    加速器没开时这些站会一路挂到超时（TIMEOUT=20 秒），一次检索就是 4 分钟起步。
    改成并发后总耗时约等于最慢的那一站。返回 [(site, rows, 耗时秒), ...]，
    顺序与传入的 sites 一致，方便上层按原站点顺序写回耗时。
    """
    sites = list(sites or [])
    if not sites:
        return []
    out = [None] * len(sites)
    sem = threading.Semaphore(cap)

    def work(idx, site):
        with sem:
            t0 = time.time()
            try:
                got = s_custom(site, q)
            except Exception:
                got = []
            out[idx] = (site, got, time.time() - t0)

    ths = []
    for i, s in enumerate(sites):
        t = threading.Thread(target=work, args=(i, s))
        t.daemon = True
        t.start()
        ths.append(t)
    for t in ths:
        t.join()
    return [x for x in out if x is not None]


def discover_all(q, src="all", limit=40):
    """把三个源的结果并成一张表，每行带 site / rel，交给界面按来源标列。
    2DFan 和 VNDB 并发跑（两边互不依赖），GGBases 要等 2DFan 的厂牌名。"""
    rows, seeds, brand = [], [], ""
    box = {}

    def w_2dfan():
        try:
            box["2dfan"] = discover_games(q, limit)
        except Exception:
            box["2dfan"] = ([], [])

    def w_vndb():
        try:
            box["vndb"] = vndb_similar(q)
        except Exception:
            box["vndb"] = ([], None)

    ths = []
    if src in ("all", "2dfan"):
        t = threading.Thread(target=w_2dfan)
        t.daemon = True
        t.start()
        ths.append(t)
    if src in ("all", "vndb"):
        t = threading.Thread(target=w_vndb)
        t.daemon = True
        t.start()
        ths.append(t)
    for t in ths:
        t.join()

    if "2dfan" in box:
        rs, sd = box["2dfan"]
        if sd:
            brand = get_brand(sd[0][0])
        for r in rs:
            site = r.get("site") or ""
            if "同品牌" in site:
                rel = ("同公司 · " + brand) if brand else "同一家公司"
            elif "同题材" in site:
                m = re.search(r"同题材:([^)]+)\)$", site)
                rel = "同题材 · " + (m.group(1) if m else "标签")
            elif "同标签" in site:
                m = re.search(r"同标签:([^)]+)\)$", site)
                rel = "同标签 · " + (m.group(1) if m else "标签")
            else:
                rel = r.get("typ") or "相关"
            rows.append(dict(site="2DFan", rel=rel, title=r.get("title") or "",
                             link=r.get("link") or "", sid=str(r.get("sid") or ""),
                             date="-", note="目录（只有补丁 / 存档）"))
        seeds.append(("2DFan", sd[0][1] if sd else ""))
    if "vndb" in box:
        rs2, seed = box["vndb"]
        rows.extend(rs2)
        seeds.append(("VNDB", (seed or {}).get("title") or ""))
    if src in ("all", "gg"):
        if not brand:
            _sid, brand = brand_of(q)
        rows.extend(gg_by_brand(brand, q))
    # sites.json 登记的其余站点（南+/AS/绯月/F95/Bangumi/Steam/DLsite 等），受各站 on 开关控制
    # 这些站互不依赖，和 GGBases 一起并发跑，避免总耗时变成各站耗时之和
    _site_box = []

    def w_sites():
        todo = [s for s in load_sites()
                if s.get("on") is not False and s.get("name", "") != "VNDB"]
        _site_box.extend(run_sites_parallel(todo, q))

    _site_thread = None
    if src == "all":
        _site_thread = threading.Thread(target=w_sites)
        _site_thread.daemon = True
        _site_thread.start()
    if src in ("all", "gg"):
        if not brand:
            _sid, brand = brand_of(q)
        rows.extend(gg_by_brand(brand, q))
    if _site_thread is not None:
        _site_thread.join()
    for site, got, _dt in _site_box:
        sname = site.get("name", "")
        for r in got:
            st = str(r.get("status") or "")
            title = r.get("title") or ""
            # 纯状态行（标题是括号提示语：无结果 / 失败 / 需登录 / 跳过）不进结果表
            if title.startswith("("):
                continue
            rows.append(dict(
                site=r.get("site") or sname,
                rel=r.get("typ") or "相关",
                title=title,
                link=r.get("link") or "",
                sid=str(r.get("sid") or ""),
                date=r.get("date") or "-",
                note=st))
    return rows, seeds


def dump_all(rows, path):
    cols = ["site", "rel", "title", "link", "sid", "date", "note"]
    try:
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write("\t".join(cols) + "\n")
            for r in rows:
                f.write("\t".join(str(r.get(c, "")).replace("\t", " ") for c in cols) + "\n")
    except Exception as e:
        # Excel / 记事本开着这个 tsv 时 Windows 会锁文件，别让整个流程崩在这儿
        print("结果没写进去（%s）：%s 可能正被其它程序打开，关掉再试。"
              % (type(e).__name__, os.path.basename(path)))


# ---------- 按「类型」浏览全站：2DFan 的标签目录 + 标签作品页 ----------
TAGS_CACHE = "tags_index.json"
# 这些不是类型，是资源属性，混进类型下拉会误导
TAG_DROP = {"汉化", "ai翻译", "AI翻译", "人工汉化", "机翻", "存档", "免dvd", "免认证",
            "补丁", "汉化补丁", "全年龄", "生肉", "移植", "同人"}


def tags_index(refresh=False, max_age_days=7):
    """2DFan 标签目录：name + 作品数，按作品数降序。缓存 7 天。"""
    path = os.path.join(HERE, TAGS_CACHE)
    if not refresh and os.path.exists(path):
        try:
            with open(path, encoding="utf-8") as f:
                data = json.load(f)
            if time.time() - float(data.get("ts", 0)) < max_age_days * 86400:
                return data.get("tags") or []
        except Exception:
            pass
    try:
        h = fetch("https://2dfan.com/tags", use_proxy=True)
    except Exception as e:
        print("标签目录抓取失败: %s" % type(e).__name__)
        return []
    out = []
    for m in re.finditer(
            r'<a class="tag-chip[^"]*" href="/tags/([^"]+)">\s*'
            r'<span class="tag-chip__name">([^<]+)</span>\s*'
            r'<span class="tag-chip__count">([\d,]+)</span>', h):
        name = html_lib.unescape(m.group(2)).strip()
        if not name or name in TAG_DROP:
            continue
        try:
            n = int(m.group(3).replace(",", ""))
        except Exception:
            n = 0
        out.append(dict(name=name, count=n, href="/tags/" + m.group(1)))
    out.sort(key=lambda x: -x["count"])
    try:
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"ts": time.time(), "tags": out}, f, ensure_ascii=False)
    except Exception:
        pass
    return out


def browse_tag(tag, order="score", human=False, page=1, limit=24):
    """按类型标签列全站作品；tag 传空则是全站浏览（不挑类型）。
    order: score 评分 / hot 热度 / new 最新。"""
    ordmap = {"score": "score", "hot": "comments_count", "new": "released_at"}
    base = ("https://2dfan.com/tags/" + urllib.parse.quote(tag)) if tag else "https://2dfan.com/subjects"
    qs = ["page=%d" % max(1, int(page)), "order=" + ordmap.get(order, "score")]
    if human:
        qs.append("trans_status=only_human")
    url = base + "?" + "&".join(qs)
    if tag:
        rel = "类型 · " + tag
    else:
        rel = {"score": "全站 · 评分最高", "hot": "全站 · 最热", "new": "全站 · 最新"}.get(order, "全站")
    try:
        h = fetch(url)
    except Exception as e:
        print("标签页抓取失败: %s" % type(e).__name__)
        return [], url
    out = []
    parts = re.split(r'(?=<div class="subject-card" id="subject_card_)', h)
    for p in parts[1:]:
        m = re.search(r'id="subject_card_(\d+)"', p)
        if not m:
            continue
        sid = m.group(1)
        mt = re.search(r'class="subject-card-title">\s*<a[^>]*>([^<]+)</a>', p)
        if not mt:
            continue
        title = html_lib.unescape(mt.group(1)).strip()
        bits = []
        ms = re.search(r'class="subject-card-score-value">([\d.]+)<', p)
        mc = re.search(r'class="subject-card-score-count">(\d+)人评价', p)
        if ms:
            bits.append("★" + ms.group(1) + ("（%s 人）" % mc.group(1) if mc else ""))
        mb = re.search(r'品牌:</span>[\s\S]{0,240}?<a[^>]*>([^<]+)</a>', p)
        if mb:
            bits.append(html_lib.unescape(mb.group(1)).strip())
        md = re.search(r'<time datetime="([\d-]+)"', p)
        date = md.group(1) if md else "-"
        out.append(dict(site="2DFan", rel=rel, title=title,
                        link="https://2dfan.com/subjects/" + sid, sid=sid,
                        date=date, note=" · ".join(bits)))
        if len(out) >= limit:
            break
    return out, url


# ---------- 多标签交集 ----------
# 2DFan 的标签页只能挂一个标签（/tags/A 加 B 一律 404 或退回全站），
# 所以组合搜索只能本地做：以作品数最少的标签当主列表，逐页取候选，
# 再并发核对每个候选的作品页标签集，全部命中才算交集。
TAG_OF_CACHE = "tags_of_subject.json"
_TAG_OF = {}


def _tagof_load():
    global _TAG_OF
    if _TAG_OF:
        return _TAG_OF
    try:
        with open(os.path.join(HERE, TAG_OF_CACHE), encoding="utf-8") as f:
            data = json.load(f)
        _TAG_OF = data.get("m") or {}
    except Exception:
        _TAG_OF = {}
    return _TAG_OF


def _tagof_save():
    try:
        with open(os.path.join(HERE, TAG_OF_CACHE), "w", encoding="utf-8") as f:
            json.dump({"ts": time.time(), "m": _TAG_OF}, f, ensure_ascii=False)
    except Exception:
        pass


def _tagkey(name):
    return (name or "").strip().lower().replace(" ", "").replace("　", "")


def tags_of_many(sids, workers=8, verbose=False):
    """并发取一批作品页的标签集（带磁盘缓存，反复搜同一批不再重抓）"""
    m = _tagof_load()
    todo = [s for s in dict.fromkeys(sids) if s and s not in m]
    if todo:
        lock = threading.Lock()

        def work(sid):
            try:
                t = get_tags(sid)
            except Exception:
                t = []
            if t:
                with lock:
                    m[sid] = t

        for i in range(0, len(todo), workers):
            batch = todo[i:i + workers]
            ths = [threading.Thread(target=work, args=(s,), daemon=True) for s in batch]
            for t in ths:
                t.start()
            for t in ths:
                t.join()
        _tagof_save()
        if verbose:
            print("  核对了 %d 个作品页的标签" % len(todo))
    return m


def browse_tags(tags, order="score", human=False, page=1, limit=24, max_pages=6, verbose=False):
    """多标签交集浏览。1 个标签或全站直接走 browse_tag。"""
    tags = [t.strip() for t in (tags or []) if t and t.strip()
            and t.strip().lower() not in ("all", "*", "全部", "全站")]
    if len(tags) <= 1:
        return browse_tag(tags[0] if tags else "", order, human, page, limit)

    try:
        idx = {_tagkey(t["name"]): int(t["count"]) for t in tags_index()}
    except Exception:
        idx = {}
    # 作品数最少的标签当主列表：候选最少，翻页最省
    ordered = sorted(tags, key=lambda t: idx.get(_tagkey(t), 10 ** 9))
    keys = [_tagkey(t) for t in ordered]
    # 展示顺序按用户勾选的原始顺序，不跟着内部排序走
    rel = "类型 · " + " + ".join(tags)

    cands, seen, got = [], set(), []
    first_url = ""
    p0 = max(1, int(page))
    for pg in range(p0, p0 + max_pages):
        rows, url = browse_tag(ordered[0], order, human, pg, limit=20)
        if not first_url:
            first_url = url
        if not rows:
            break
        for r in rows:
            if r["sid"] not in seen:
                seen.add(r["sid"])
                cands.append(r)
        tmap = tags_of_many([r["sid"] for r in cands])
        got = []
        for r in cands:
            tset = {_tagkey(x) for x in (tmap.get(r["sid"]) or [])}
            if all(k in tset for k in keys):
                got.append(r)
        if len(got) >= limit or len(rows) < 20:
            break

    out = []
    for r in got[:limit]:
        d = dict(r)
        d["rel"] = rel
        out.append(d)
    if verbose:
        print("  扫了 %d 个候选，交集 %d 条" % (len(cands), len(got)))
    return out, first_url


# ---------- 贴吧 ----------
def s_tieba(q):
    url = "https://tieba.baidu.com/s?ie=utf-8&wd=" + urllib.parse.quote(q)
    try:
        html = fetch(url, use_proxy=False)   # 国内站直连，别绕代理
    except Exception as e:
        return [row("贴吧", "(被拦截/需登录)", url, status="需登录:" + type(e).__name__)]
    out = []
    for m in re.finditer(r'href="(/p/\d+)"[^>]*>([^<]{0,90})', html):
        t = re.sub(r"\s+", " ", m.group(2)).strip()
        if t:
            out.append(row("贴吧", t, "https://tieba.baidu.com" + m.group(1),
                           "帖子", "需登录(部分可见)"))
    return out[:6]


# ---------- 自定义站点 ----------
def load_sites():
    p = os.path.join(HERE, "sites.json")
    if os.path.exists(p):
        try:
            with open(p, encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return []
    return []


def save_sites(sites):
    """按「一个站一行」写回：保持手改可读性，UTF-8 无 BOM（json.load 读不了 BOM）"""
    p = os.path.join(HERE, "sites.json")
    if not sites:
        body = "[]\n"
    else:
        body = "[\n" + ",\n".join(
            "  " + json.dumps(s, ensure_ascii=False) for s in sites) + "\n]\n"
    with open(p, "w", encoding="utf-8", newline="\n") as f:
        f.write(body)
    return p


def timing_path():
    return os.path.join(HERE, "timing.json")


def load_timing():
    p = timing_path()
    if os.path.exists(p):
        try:
            with open(p, encoding="utf-8") as f:
                return json.load(f)
        except Exception:
            return {}
    return {}


def save_timing(d):
    try:
        with open(timing_path(), "w", encoding="utf-8", newline="\n") as f:
            json.dump(d, f, ensure_ascii=False)
        return True
    except Exception:
        return False


def sites_dump(sites):
    """给界面读的清单：启用 / 名称 / 需登录 / 走加速器 / 上次实测耗时 / 检索地址 / 备注 / cookie 文件"""
    p = os.path.join(HERE, "sites_list.tsv")
    with open(p, "w", encoding="utf-8", newline="") as f:
        f.write("on\tname\tlogin\tproxy\tsec\test\turl\tnote\tcookie\n")
        for s in sites:
            sec = s.get("sec")
            f.write("%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n" % (
                "0" if s.get("on") is False else "1",
                s.get("name", ""),
                "1" if s.get("need_login") else "0",
                "1" if s.get("proxy") else "0",
                ("%.1f" % float(sec)) if isinstance(sec, (int, float)) else "",
                "%.1f" % est_of_site(s),
                s.get("search_url", ""),
                (s.get("note", "") or "").replace("\t", " "),
                s.get("cookie_file", "") or ""))
    return p


SITE_SHARE_FIELDS = (
    "name", "search_url", "need_login", "no_search", "no_fallback",
    "proxy", "domain", "note",
)
SITE_SUBS_PATH = os.path.join(HERE, "site_subscriptions.json")


def _as_bool(v):
    if isinstance(v, bool):
        return v
    if isinstance(v, (int, float)):
        return bool(v)
    return str(v or "").strip().lower() in ("1", "true", "yes", "on", "是")


def normalize_shared_site(raw):
    """校验并清洗外部导入的站点；不带本机 cookie、耗时和启用状态。"""
    if not isinstance(raw, dict):
        raise ValueError("站点条目必须是对象")
    name = str(raw.get("name") or "").strip()
    url = str(raw.get("search_url") or "").strip()
    if not name:
        raise ValueError("站点名不能为空")
    if len(name) > 80:
        name = name[:80]
    if not url:
        raise ValueError("检索地址不能为空")
    parts = urllib.parse.urlparse(url)
    if parts.scheme not in ("http", "https") or not parts.netloc:
        raise ValueError("检索地址必须是 http(s) 网址")

    out = {"name": name, "search_url": url}
    for key in ("need_login", "no_search", "no_fallback", "proxy"):
        if key in raw:
            out[key] = _as_bool(raw.get(key))
    domain = str(raw.get("domain") or "").strip().lstrip(".")
    if domain:
        out["domain"] = domain
    note = str(raw.get("note") or "").strip()
    if note:
        out["note"] = note[:300]
    return out


def extract_site_list(data):
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        for key in ("sites", "data", "items"):
            if isinstance(data.get(key), list):
                return data[key]
    raise ValueError("文件格式应为站点数组，或包含 sites 数组的对象")


def export_sites_file(out_path):
    sites = load_sites()
    shared = []
    for s in sites:
        item = {}
        for key in SITE_SHARE_FIELDS:
            if key in s and s.get(key) not in (None, ""):
                item[key] = s.get(key)
        shared.append(item)
    body = {
        "format": "zhenhong-sites",
        "version": 1,
        "exported_at": time.strftime("%Y-%m-%d %H:%M:%S"),
        "sites": shared,
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(body, f, ensure_ascii=False, indent=2)
        f.write("\n")
    return len(shared)


SITE_IMPORT_MODES = ("skip", "overwrite")


def merge_sites(incoming, mode="skip", enable_new=False):
    """
    合并外部站点。
    - skip：同名保留本机条目；overwrite：更新共享字段，但保留本机 on/cookie_file/sec。
    - 新站点默认不勾选，避免订阅源突然拖慢搜索；显式 enable_new 才启用。
    """
    # 模式写错（比如把 overwrite 拼成 overwirte）以前会静默回落成 skip：
    # 命令看着成功了，实际却按另一种规则合并，用户根本发现不了。
    # 这里只接受 skip / overwrite，其余一律报错，由调用方把提示透出来。
    if mode not in SITE_IMPORT_MODES:
        raise ValueError(
            "未知的导入模式 %r，只支持：%s" % (mode, " / ".join(SITE_IMPORT_MODES)))
    current = load_sites()
    by_name = {}
    for idx, s in enumerate(current):
        name = str(s.get("name") or "").strip()
        if name:
            by_name[name] = idx

    added = updated = skipped = invalid = 0
    errors = []
    for n, raw in enumerate(incoming, 1):
        try:
            item = normalize_shared_site(raw)
        except Exception as e:
            invalid += 1
            if len(errors) < 5:
                errors.append("第%d条：%s" % (n, e))
            continue

        name = item["name"]
        if name in by_name:
            idx = by_name[name]
            if mode == "overwrite":
                old = current[idx]
                for key in SITE_SHARE_FIELDS:
                    if key in item:
                        old[key] = item[key]
                # 本机状态不被分享文件覆盖
                updated += 1
            else:
                skipped += 1
            continue

        item["on"] = bool(enable_new)
        current.append(item)
        by_name[name] = len(current) - 1
        added += 1

    save_sites(current)
    sites_dump(current)
    return {
        "added": added,
        "updated": updated,
        "skipped": skipped,
        "invalid": invalid,
        "errors": errors,
        "total": len(current),
    }


def import_sites_file(path, mode="skip", enable_new=False):
    with open(path, encoding="utf-8-sig") as f:
        data = json.load(f)
    incoming = extract_site_list(data)
    stats = merge_sites(incoming, mode=mode, enable_new=enable_new)
    stats["path"] = path
    return stats


def load_subscriptions():
    if not os.path.exists(SITE_SUBS_PATH):
        return []
    try:
        with open(SITE_SUBS_PATH, encoding="utf-8-sig") as f:
            data = json.load(f)
        return data if isinstance(data, list) else []
    except Exception:
        return []


def save_subscriptions(subs):
    with open(SITE_SUBS_PATH, "w", encoding="utf-8", newline="\n") as f:
        json.dump(subs, f, ensure_ascii=False, indent=2)
        f.write("\n")


def _fetch_subscription(url):
    # 订阅源可能在墙外；代理没开时 proxy_url_if_up() 会返回 None，等于直连。
    try:
        text = fetch(url, use_proxy=True)
    except Exception:
        text = fetch(url, use_proxy=False)
    data = json.loads(text)
    feed_name = ""
    if isinstance(data, dict):
        feed_name = str(data.get("name") or data.get("title") or "").strip()
    return extract_site_list(data), feed_name


def update_subscription(url, enable_new=False):
    url = (url or "").strip()
    parts = urllib.parse.urlparse(url)
    if parts.scheme not in ("http", "https") or not parts.netloc:
        raise ValueError("订阅地址必须是 http(s) 网址")

    incoming, feed_name = _fetch_subscription(url)
    stats = merge_sites(incoming, mode="overwrite", enable_new=enable_new)
    now = time.strftime("%Y-%m-%d %H:%M:%S")

    subs = load_subscriptions()
    found = False
    for item in subs:
        if item.get("url") == url:
            item.update({
                "name": feed_name or item.get("name") or url,
                "last_update": now,
                "last_added": stats["added"],
                "last_updated": stats["updated"],
                "last_invalid": stats["invalid"],
                "last_error": "",
            })
            found = True
            break
    if not found:
        subs.append({
            "url": url,
            "name": feed_name or url,
            "added_at": now,
            "last_update": now,
            "last_added": stats["added"],
            "last_updated": stats["updated"],
            "last_invalid": stats["invalid"],
            "last_error": "",
        })
    save_subscriptions(subs)
    stats["url"] = url
    stats["feed_name"] = feed_name
    return stats


def update_all_subscriptions(enable_new=False):
    subs = load_subscriptions()
    if not subs:
        return {"feeds": 0, "added": 0, "updated": 0, "invalid": 0, "errors": []}

    total = {"feeds": len(subs), "added": 0, "updated": 0, "invalid": 0, "errors": []}
    now = time.strftime("%Y-%m-%d %H:%M:%S")
    for item in subs:
        url = item.get("url") or ""
        try:
            incoming, feed_name = _fetch_subscription(url)
            stats = merge_sites(incoming, mode="overwrite", enable_new=enable_new)
            item.update({
                "name": feed_name or item.get("name") or url,
                "last_update": now,
                "last_added": stats["added"],
                "last_updated": stats["updated"],
                "last_invalid": stats["invalid"],
                "last_error": "",
            })
            total["added"] += stats["added"]
            total["updated"] += stats["updated"]
            total["invalid"] += stats["invalid"]
        except Exception as e:
            item["last_error"] = str(e)[:200]
            if len(total["errors"]) < 5:
                total["errors"].append("%s：%s" % (url, e))
    save_subscriptions(subs)
    return total


# 没实测过的站，按站点性质给个粗估（秒），界面拿它算总计
EST_SEC = {
    "南+": 13.0, "Anime-Sharing": 9.0, "绯月": 6.0, "Bangumi": 9.0,
    "VNDB": 4.0, "115": 0.5, "百度": 0.5, "2DFan": 8.0, "贴吧": 6.0,
}


def est_of_site(s):
    sec = s.get("sec")
    if isinstance(sec, (int, float)):
        return float(sec)
    name = s.get("name", "")
    for k, v in EST_SEC.items():
        if name.startswith(k) or k in name:
            return v
    return 8.0


# ---------- Anime-Sharing（XenForo：先取 _xfToken 再 POST 检索） ----------
def clean_title(s):
    t = re.sub(r"<[^>]+>", "", s)
    t = html.unescape(t).replace("\xa0", " ")
    t = re.sub(r"^\[(?:Japanese|English|Chinese|Raw)\]\s*", "", t, flags=re.I)
    t = re.sub(r"\s+", " ", t).strip()
    return t


def s_as_static(q):
    base = "https://www.anime-sharing.com"
    try:
        form = fetch(base + "/search/", use_proxy=True)
    except Exception as e:
        return [row("Anime-Sharing", "(检索页打不开)", base + "/search/",
                    status="失败:" + type(e).__name__)]
    tok = re.search(r'name="_xfToken"\s+value="([^"]+)"', form)
    if not tok:
        return [row("Anime-Sharing", "(拿不到 _xfToken，多半是登录态失效)",
                    base + "/search/", status="需登录")]
    r = None
    for attempt in range(3):
        try:
            # 请求走统一出口（代理坏时自动切直连）；下面这段 flood check 是 XenForo 的站点协议，
            # 不是通用重试，等待时长按它自己的规则算
            r = http_request("POST", base + "/search/search",
                             data={"_xfToken": tok.group(1), "keywords": q, "order": "relevance"},
                             proxy=PROXY_ON, allow_redirect=False, tries=1)
        except Exception as e:
            return [row("Anime-Sharing", "(提交检索失败)", base + "/search/",
                        status="失败:" + type(e).__name__)]
        # XenForo 的 flood check：要么 429，要么回一页 "wait at least N seconds"
        m_wait = re.search(r"wait (?:at least )?(\d+) second", r.text or "", re.I)
        if r.status_code == 429 or (not r.headers.get("Location") and m_wait):
            pause = (int(m_wait.group(1)) + 2) if m_wait else 20 * (attempt + 1)
            pause = min(pause, 90)
            print("  [AS] 搜索限流，等 %d 秒后重试（第 %d 次）" % (pause, attempt + 1))
            time.sleep(pause)
            continue
        break
    loc = r.headers.get("Location") or ""
    if not loc:
        note = "限流·已重试3次" if r.status_code == 429 or m_wait else "失败:%d" % r.status_code
        return [row("Anime-Sharing", "(没拿到结果页跳转)", base + "/search/", status=note)]
    if loc.startswith("/"):
        loc = base + loc
    try:
        html = fetch(loc, use_proxy=True)
    except Exception as e:
        return [row("Anime-Sharing", "(结果页打不开)", loc, status="失败:" + type(e).__name__)]
    out, seen = [], set()
    for href, title in re.findall(
            r'<h3 class="contentRow-title">\s*<a href="([^"]+)"[^>]*>(.*?)</a>', html, re.S):
        t = clean_title(title)
        u = urllib.parse.urljoin(base, href)
        tid = re.search(r"/threads/(?:[^./]+\.)?(\d+)", u)
        key = tid.group(1) if tid else u
        if not t or key in seen or t in seen:
            continue
        seen.add(key)
        seen.add(t)
        out.append(row("Anime-Sharing", t, u, guess_type(t), "帖子"))
    return out[:8] or [row("Anime-Sharing", "(无结果)", loc, status="无结果")]


# ---------- 浏览器兜底（静态失败/无结果时才走，需 9223 专用窗口开着） ----------
def browser_rows(name, q, entry=None):
    try:
        import browser_search as bs
    except Exception:
        return None
    try:
        if not bs.available():
            return None
        items = bs.search(name, q, entry)
    except Exception:
        return None
    if not items:
        return []
    out, seen = [], set()
    for it in items:
        t = clean_title(it.get("t") or "")
        u = it.get("h") or ""
        if not t or not u or u in seen:
            continue
        seen.add(u)
        out.append(row(name, t, u, guess_type(t), "候选(浏览器)"))
    return out[:8]


def with_fallback(name, q, static_rows, entry=None):
    """静态结果可用就直接用；否则换浏览器兜底"""
    def bad(rs):
        if not rs:
            return True
        return all(("%s" % (r.get("status") or "")).startswith(("失败", "需登录", "无结果"))
                   for r in rs)

    force = os.environ.get("PF_FORCE_BROWSER") == "1"
    if not force and not bad(static_rows):
        return static_rows
    fb = browser_rows(name, q, entry)
    if fb:
        return fb
    if fb == [] and static_rows:
        # 浏览器也没结果：保留静态的说明行，但标明兜底已试过
        for r in static_rows:
            if "%s" % (r.get("status") or ""):
                r["status"] = (r["status"] + "·浏览器无果")[:14]
        return static_rows
    return static_rows


# ---------- 绯月 KF（PHPWind：POST 全文表单） ----------
def s_kf_static(q):
    url = "https://bbs.kfpromax.com/search.php"
    data = {"step": "2", "method": "AND", "sch_area": "0", "s_type": "forum",
            "f_fid": "all", "orderway": "lastpost", "asc": "DESC",
            "keyword": q, "pwuser": "", "submit": "全站搜索"}
    s = SESSION or new_session()
    try:
        r = s.post(url, data=data, timeout=TIMEOUT, verify=False)
    except Exception as e:
        return [row("绯月 KF", "(检索失败)", url, status="失败:" + type(e).__name__)]
    if r.status_code >= 400:
        return [row("绯月 KF", "(检索被拒)", url, status="失败:%d" % r.status_code)]
    out, seen = [], set()
    pat = (r'<td style="text-align:left;"><a href="(read\.php\?tid=\d+[^"]*)"[^>]*>'
           r'(.*?)</a></td>\s*<td>([^<]*)</td>')
    for m in re.finditer(pat, r.text, re.S):
        t = clean_title(m.group(2))
        u = urllib.parse.urljoin(url, m.group(1))
        if not t or u in seen:
            continue
        seen.add(u)
        out.append(row("绯月 KF", t, u, guess_type(t), m.group(3).strip()))
    return out[:8] or [row("绯月 KF", "(无结果)", url, status="无结果")]


def s_as(q):
    return with_fallback("Anime-Sharing", q, s_as_static(q))


def s_kf(q):
    return with_fallback("绯月 KF", q, s_kf_static(q),
                         entry="https://bbs.kfpromax.com/search.php")


# ---------- 51ACG 次元小屋（Discuz：GET 搜索，帖链 thread-xxxx） ----------
def s_51acg_static(q):
    # 51ACG 在国内，直连即可（绕代理反而更容易被拦）
    url = "https://51-acg.com/search.php?mod=forum&searchsubmit=true&srchtxt=" + urllib.parse.quote(q)
    try:
        html = fetch(url, use_proxy=False)
    except Exception as e:
        return [row("51ACG 次元小屋", "(检索失败)", url, status="失败:" + type(e).__name__)]
    out, seen = [], set()
    pat = r'<h3 class="xs3">\s*<a href="([^"]+)"[^>]*>(.*?)</a>'
    for m in re.finditer(pat, html, re.S):
        t = clean_title(m.group(2))
        u = urllib.parse.urljoin(url, m.group(1))
        if not t or u in seen:
            continue
        seen.add(u)
        out.append(row("51ACG 次元小屋", t, u, guess_type(t), "候选"))
    return out[:8] or [row("51ACG 次元小屋", "(无结果)", url, status="无结果")]


def s_51acg(q):
    return with_fallback("51ACG 次元小屋", q, s_51acg_static(q),
                         entry="https://51-acg.com/")


def s_sp(q):
    """南+：只有登录账号能用标题搜索，且 10 秒只能搜一次。"""
    site = next((x for x in load_sites() if x.get("name", "").startswith("南+")), {})
    name = site.get("name", "南+ South-Plus")
    url = site.get("search_url", "https://www.south-plus.net/search.php?keyword={q}").replace(
        "{q}", urllib.parse.quote(q))
    # 加速器没开时这站根本连不上，直接跳过，别白等两次超时
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", url, status="跳过")]
    ok, note = check_site(name) if site.get("need_login") else (True, "")
    if ok is False:
        return [row(name, "(南+ 登录失效，先在专用窗口登一次)", url, status="需登录")]
    wait = 11 - (time.time() - _sp_last[0])
    if wait > 0:
        time.sleep(min(wait, 11))
    data = {"step": "2", "keyword": q, "method": "OR", "pwuser": "", "sch_area": "0",
            "asc": "DESC", "submit": "提 交", "f_fid": "all", "sch_time": "all",
            "orderway": "lastpost"}
    try:
        # 重试交给统一出口：连接类错误切直连兜底，限流才退避重试
        page = fetch_post("https://www.south-plus.net/search.php", data,
                          use_proxy=bool(site.get("proxy")), timeout=40,
                          tries=3, backoff=2)
    except Exception as e:
        return [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    _sp_last[0] = time.time()
    if "不能搜索主题和内容" in page:
        return [row(name, "(账号只能搜标题，搜不了正文)", url, status="限标题")]
    if "没有查找匹配的内容" in page:
        return [row(name, "(南+ 没有匹配的帖子)", url, status="无结果")]
    if "只能进行一次搜索" in page or "不能使用搜索功能" in page:
        return [row(name, "(搜索被限流/无权限)", url, status="限流")]
    out, seen = [], set()
    for m in re.finditer(r'href="(read\.php\?tid-[^"]+)"[^>]*>(.*?)</a>', page, re.S):
        rel, raw = m.group(1), m.group(2)
        tid = rel.split("tid-", 1)[1].split("-", 1)[0]
        t = re.sub("<[^>]+>", "", raw)
        t = html_lib.unescape(t).replace("\xa0", " ")
        t = re.sub(r"\s+", " ", t).strip()
        if not t or tid in seen:
            continue
        if re.match(r"^\d{4}-\d{2}-\d{2}", t):
            continue
        seen.add(tid)
        out.append(row(name, t[:90], "https://www.south-plus.net/" + rel,
                       "帖子", "候选"))
    if not out:
        return [row(name, "(南+ 没有匹配的帖子)", url, status="无结果")]
    return out[:8]


# ---------- Bangumi（条目库：中文名、有没有中文版的参照） ----------
def s_bgm(q):
    """bgm.tv 条目搜索，cat=4 只搜「游戏」分类。
    这站国内直连超时，必须走加速器；代理没开就直接跳过，别白等 20 秒。"""
    name = "Bangumi"
    url = "https://bgm.tv/subject_search/%s?cat=4" % urllib.parse.quote(q)
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", url, status="跳过")]
    try:
        html = None
        last_e = None
        try:
            # 重试交给统一出口：限流才退避重试，连接类错误切直连兜底
            r = http_request("GET", url, proxy=PROXY_ON, tries=3, backoff=1.5)
            html = _decode(r)
        except Exception as e:
            last_e = e
        if html is None:
            raise last_e
    except Exception as e:
        return [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    out, seen = [], set()
    pat = r'href="(/subject/\d+)"[^>]*>\s*(?:<[^>]+>\s*)*([^<]{2,90})'
    for m in re.finditer(pat, html):
        href, t = m.group(1), re.sub(r"\s+", " ", m.group(2)).strip()
        if not t or href in seen:
            continue
        seen.add(href)
        out.append(row(name, t[:90], "https://bgm.tv" + href, "条目", "资料/中文名"))
    if not out:
        return [row(name, "(没有匹配的条目)", url, status="无结果")]
    # Bangumi 是模糊分词检索，"俺と…" 这种会把一堆无关条目带出来；只留前 3 条当参照
    return out[:3]


def s_f95(q):
    """F95zone：XenForo 搜索要先 GET 表单页取 _xfToken，再 POST /search/search 才出结果；
    访客连游戏页都过不去（Cloudflare 弹 Just a moment），搜索也要求登录。"""
    name = "F95zone"
    cf_name = "cookies_f95.json"
    # 加速器没开时这站是 Cloudflare + 需要隧道，直连只会挂到超时
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)",
                    "https://f95zone.to/search/", status="跳过")]
    for _s in load_sites():
        if _s.get("name") == "F95zone" and _s.get("cookie_file"):
            cf_name = _s["cookie_file"]
            break
    cf = os.path.join(HERE, cf_name)
    if not os.path.exists(cf):
        return [row(name, "(要先去 f95zone.to 登录，再把 cookie 导出成 %s)" % cf_name,
                    "https://f95zone.to/search/", status="需登录")]
    try:
        form = fetch("https://f95zone.to/search/", use_proxy=True)
        mt = re.search(r'name="_xfToken" value="([^"]+)"', form)
        token = mt.group(1) if mt else ""
        data = {"keywords": q, "search_type": "thread", "_xfToken": token, "order": "relevance"}
        html = fetch_post("https://f95zone.to/search/search", data, use_proxy=True)
    except Exception as e:
        return [row(name, "(被 Cloudflare 拦了，重导一次 cookie 再试)",
                    "https://f95zone.to/search/", status="失败:" + type(e).__name__)]
    if "Just a moment" in html:
        return [row(name, "(Cloudflare 校验没过，cookie 里的 cf_clearance 过期了)",
                    "https://f95zone.to/search/", status="需登录")]
    if "Log in" in html and "/threads/" not in html:
        return [row(name, "(登录态失效了)", "https://f95zone.to/search/", status="需登录")]
    out, seen = [], set()
    for m in re.finditer(r'<a href="(/threads/[^"?#]+)"[^>]*>(.*?)</a>', html, re.S):
        href, inner = m.group(1), m.group(2)
        if "/reviews/" in href:
            continue
        title = re.sub(r"<[^>]+>", "", inner)
        title = html_lib.unescape(re.sub(r"\s+", " ", title)).strip()
        if not title or href in seen:
            continue
        seen.add(href)
        sid = href.rsplit(".", 1)[-1].rstrip("/")
        out.append(row(name, title, "https://f95zone.to" + href, "游戏帖", "需登录", sid=sid))
    if not out:
        return [row(name, "(没搜到，或者搜索结果页结构变了)", "https://f95zone.to/search/", status="无结果")]
    return out[:5]


# ---------- Steam 商店（官方发行 / 官中综合目录） ----------
def _clean_steam_title(raw):
    t = clean_title(raw)
    # 结果卡片整行混了发售日 / 价格 / 折扣，截到日期标记之前
    t = re.split(r"\d{4}\s*年\s*\d{1,2}\s*月|\d{4}-\d{2}-\d{2}", t)[0]
    t = re.sub(r"\s*(?:HK\$|¥|\$|€|£|-?\d+(?:\.\d+)?%|折扣|起).*$", "", t)
    return t.strip()


def s_steam(q):
    """Steam 商店搜索：官方发行 / 官中综合。国内直连超时，必须走加速器。
    条目是一个大包 <a data-ds-appid>，标题在 .title 里，按块切再取 href/appid/title。"""
    name = "Steam 商店"
    url = "https://store.steampowered.com/search/?term=" + urllib.parse.quote(q)
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", url, status="跳过")]
    try:
        html = fetch(url, use_proxy=True)
    except Exception as e:
        return [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    blocks = re.split(r'(?=<a [^>]*data-ds-appid="\d+")', html)
    out, seen = [], set()
    for b in blocks:
        mid = re.search(r'data-ds-appid="(\d+)"', b)
        mh = re.search(r'href="([^"]*)"', b)
        mt = re.search(r'<span class="title">(.*?)</span>', b, re.S)
        if not (mid and mh and mt):
            continue
        href = mh.group(1)
        if not re.search(r"/app/\d+", href) or mid.group(1) in seen:
            continue
        seen.add(mid.group(1))
        t = _clean_steam_title(mt.group(1))
        if len(t) < 2:
            continue
        out.append(row(name, t[:90], urllib.parse.urljoin(url, href), "游戏",
                       "官方/商店", sid=mid.group(1)))
    if not out:
        return [row(name, "(没有匹配的条目)", url, status="无结果")]
    return out[:8]


# ---------- DLsite（日本同人综合新作首发） ----------
def s_dlsite(q):
    name = "DLsite"
    url = "https://www.dlsite.com/maniax/fsr/=/keyword/%s/" % urllib.parse.quote(q)
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", url, status="跳过")]
    try:
        html = fetch(url, use_proxy=True)
    except Exception as e:
        return [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    out, seen = [], set()
    for m in re.finditer(
            r'<a[^>]+href="([^"]*?product_id/(RJ\d+)[^"]*)"([^>]*)>(.*?)</a>', html, re.S):
        href, rj, attrs, raw = m.group(1), m.group(2), m.group(3), m.group(4)
        t = clean_title(raw)
        if not t:
            mt = re.search(r'title="([^"]+)"', attrs)
            if mt:
                t = html_lib.unescape(mt.group(1)).strip()
        if len(t) < 2 or rj in seen:
            continue
        seen.add(rj)
        out.append(row(name, t[:90], urllib.parse.urljoin(url, href),
                        "同人作品", "DLsite", sid=rj))
    if not out:
        return [row(name, "(没有匹配的条目)", url, status="无结果")]
    return out[:8]


# ---------- itch.io / Getchu：静态多为 JS 渲染或反爬，抽到条目就用，抽不到走浏览器兜底 ----------
def s_generic_fallback(site, q, entry_url, href_pat, label, typ="游戏", require_proxy=False):
    name = site.get("name", label)
    use_proxy = bool(site.get("proxy"))
    # require_proxy 的站（itch.io）没有加速器就连不上，直接跳过
    if require_proxy and not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", entry_url, status="跳过")]
    try:
        html = fetch(entry_url, use_proxy=use_proxy)
    except Exception as e:
        base = [row(name, "(被拦/失败)", entry_url, status="失败:" + type(e).__name__)]
        return with_fallback(name, q, base, entry=entry_url)
    out, seen = [], set()
    for m in re.finditer(
            r'href="([^"]*?(?:%s)[^"]*)"[^>]*>(.*?)</a>' % href_pat, html, re.S):
        href, raw = m.group(1), m.group(2)
        t = clean_title(raw)
        if len(t) < 3 or href in seen:
            continue
        seen.add(href)
        out.append(row(name, t[:90], urllib.parse.urljoin(entry_url, href), typ, "候选"))
    if not out:
        base = [row(name, "(无候选，可手动打开检索页)", entry_url, status="无结果")]
        return with_fallback(name, q, base, entry=entry_url)
    return out[:8]


def s_itchio(q):
    """itch.io 搜索页：游戏标题在 class="title game_link" 的锚点里。

    别用「href 含 /g/」的通用正则：页面上 add-to-collection 按钮的 href 形如
    /g/<slug>/add-to-collection?source=search，锚点文本就是 "Add to collection"，
    而且它排在标题锚点之前 —— 一扫整列标题全被吃成同一句。
    """
    name = "itch.io"
    url = "https://itch.io/search?q=" + urllib.parse.quote(q)
    if not proxy_url_if_up():
        return [row(name, "(加速器没开，先点工具栏「加速器」)", url, status="跳过")]
    try:
        html = fetch(url, use_proxy=True)
    except Exception as e:
        base = [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
        return with_fallback(name, q, base, entry=url)
    out, seen = [], set()
    for m in re.finditer(r"<a\b([^>]*)>(.*?)</a>", html, re.S):
        attrs, raw = m.group(1), m.group(2)
        cm = re.search(r'class="([^"]*)"', attrs)
        if not cm:
            continue
        cls = cm.group(1).split()
        # 缩略图锚点 class 是 "thumb_link game_link"，没有 title，要排除
        if "title" not in cls or "game_link" not in cls:
            continue
        hm = re.search(r'href="([^"]+)"', attrs)
        if not hm:
            continue
        t = clean_title(raw)
        if len(t) < 2:
            continue
        href = urllib.parse.urljoin(url, hm.group(1))
        if href in seen:
            continue
        seen.add(href)
        out.append(row(name, t[:90], href, "游戏", "候选"))
    if not out:
        base = [row(name, "(无候选，可手动打开检索页)", url, status="无结果")]
        return with_fallback(name, q, base, entry=url)
    return out[:8]


def s_vndb(q):
    """VNDB：走 kana API 拿结构化结果。

    别用通用网页抓取 —— vndb.org 的搜索页是 JS 渲染的，静态 HTML 里只剩
    "Random visual novel" 这类推荐文案，抓回来是噪声不是结果。
    """
    name = "VNDB"
    url = "https://vndb.org/v?q=%s" % urllib.parse.quote(q)
    try:
        d = _vndb("/vn", {"filters": ["search", "=", q],
                          "fields": "id,title,alttitle,released,rating,votecount",
                          "results": 8, "sort": "searchrank"})
    except Exception as e:
        return [row(name, "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    out = []
    for v in ((d or {}).get("results") or []):
        t = (v.get("title") or "").strip()
        alt = (v.get("alttitle") or "").strip()
        if alt and alt != t:
            t = t + " / " + alt
        if not t:
            continue
        bits = []
        if v.get("released"):
            bits.append(str(v["released"]))
        if v.get("rating"):
            bits.append("评分 %.1f" % float(v["rating"]))
        out.append(row(name, t[:90], "https://vndb.org/" + str(v.get("id")),
                       "条目", " · ".join(bits), date=str(v.get("released") or "-"),
                       sid=str(v.get("id") or "")))
    if not out:
        return [row(name, "(没有匹配的条目)", url, status="无结果")]
    return out


def s_custom(site, q):
    name = site.get("name", "")
    url = site["search_url"].replace("{q}", urllib.parse.quote(q))
    if name.startswith("南+"):
        return s_sp(q)
    if name.startswith("Anime-Sharing"):
        return s_as(q)
    if name.startswith("VNDB"):
        return s_vndb(q)
    if name.startswith("绯月"):
        return s_kf(q)
    if name.startswith("Bangumi"):
        return s_bgm(q)
    if name.startswith("F95"):
        return s_f95(q)
    if name.startswith("Steam"):
        return s_steam(q)
    if name.startswith("DLsite"):
        return s_dlsite(q)
    if name.startswith("itch"):
        return s_itchio(q)
    if name.startswith("Getchu"):
        entry = site["search_url"].replace("{q}", urllib.parse.quote(q))
        return s_generic_fallback(site, q, entry, r"soft\.phtml\?id=", "Getchu")
    if name.startswith("51ACG"):
        return s_51acg(q)
    if site.get("skip"):
        return [row(site["name"], "(" + site.get("note", "跳过") + ")", url,
                    status="手动打开")]
    if site.get("no_search"):
        return [row(site["name"], "(该站没有检索入口)", url, status="手动打开")]
    if site.get("need_login"):
        ok, note = check_site(site["name"])
        if ok is False:
            if site.get("proxy"):
                return [row(site["name"], "(这站搜索要登录账号，先在专用窗口登一次)", url,
                            status="需登录")]
            return [row(site["name"], "(登录失效，需重新登录)", url,
                        status="需登录:" + note)]
    try:
        html = fetch(url, use_proxy=bool(site.get("proxy")))
    except Exception as e:
        return [row(site["name"], "(被拦/失败)", url, status="失败:" + type(e).__name__)]
    if "不能使用搜索功能" in html or "不能使用搜索" in html:
        return [row(site["name"], "(账号已登录，但这个用户组没有搜索权限)", url,
                    status="无搜索权限")]
    if "登录后查看" in html or "请先登录" in html or "您好，请先登录" in html:
        return [row(site["name"], "(登录失效，需重新登录)", url, status="需登录")]
    out = []
    pat = (r'href="([^"]*?(?:/subjects/|/threads/|/thread/|read\.php\?tid=|/p/|/v/'
           r'|/s/1|/showthread|/app/|product_id/RJ|/g/|soft\.phtml\?id=)[^"]*)"[^>]*>\s*([^<]{2,90})')
    for m in re.finditer(pat, html):
        t = re.sub(r"\s+", " ", m.group(2)).strip()
        if not t:
            continue
        out.append(row(site["name"], t, urllib.parse.urljoin(url, m.group(1)),
                       guess_type(t), "候选"))
    if not out:
        base = [row(site["name"], "(无候选，可手动打开检索页)", url, status="无结果")]
        if site.get("no_fallback"):
            return base
        return with_fallback(site["name"], q, base, entry=url)
    return out[:8]


# ---------- 查「这个游戏有没有现成汉化补丁」 ----------
_KW_NOISE = ["完整汉化版", "完整汉化", "汉化补丁", "汉化版", "中文版", "官方中文", "官中",
             "未加密", "免安装", "硬盘版", "绿色版", "免认证", "破解版", "整合版", "汉化",
             "_final", "_start", "-pc", "_pc", "pc版"]


# 目录名本身没有辨识度，搜了也是乱命中，直接判「判断不了」
_KW_GENERIC = {"pc", "game", "data", "start", "demo", "test", "setup", "app", "main",
               "win", "x64", "x86", "bin", "dist", "build", "new", "old",
               "电脑", "游戏", "文件", "程序", "新建文件夹", "未命名"}


def clean_game_kw(name):
    """目录名→搜索关键词：剥掉「完整汉化版/未加密/v1.0/_start」这类尾巴"""
    s = name or ""
    # 先剥掉 [汉化ver5]（R18）这类附加标注，否则下面的噪音词会从括号里开始截
    s = re.sub(r"[\(（\[【].*?[\)）\]】]", " ", s)
    for t in _KW_NOISE:
        i = s.lower().find(t.lower())
        if i >= 2:  # 前面至少留两个字，避免 "汉化xxx" 这种开头就把整串砍光
            s = s[:i]
    s = re.sub(r"(?i)[\s_\-\.~～]*(v|ver)\.?\s*\d+([\._]\d+)*$", "", s)
    return s.strip(" ._-~　～")


def _common_run(a, b, minlen=3, cap=12):
    """a 里最长的、也出现在 b 里的连续片段长度。用来挡 2DFan 的模糊结果"""
    a = re.sub(r"[^\w\u3040-\u30ff\u4e00-\u9fff]", "", (a or "")).lower()
    b = re.sub(r"[^\w\u3040-\u30ff\u4e00-\u9fff]", "", (b or "")).lower()
    if not a or not b:
        return 0
    for L in range(min(len(a), cap), minlen - 1, -1):
        for i in range(len(a) - L + 1):
            if a[i:i + L] in b:
                return L
    return 0


def _vndb_names(name):
    """英文/罗马字名 → VNDB 上这部游戏的日文原名、中文名。
    中文名不用这个（VNDB 搜中文基本搜不到），交给 2DFan 自己模糊对。"""
    if not re.search(r"[a-zA-Z]", name) or re.search(r"[\u4e00-\u9fff\u3040-\u30ff]", name):
        return []
    try:
        d = _vndb("/vn", {"filters": ["search", "=", name],
                          "fields": "id,title,alttitle,titles.title,titles.lang",
                          "results": 3, "sort": "searchrank"}, timeout=15)
    except Exception:
        return []
    res = d.get("results") or []
    if not res:
        return []
    v = res[0]
    t0 = v.get("title") or ""
    # 第一名都对不上就别猜，宁可标问号；但 VNDB 只返回一条时就是它
    # （英文名和罗马字经常差很远，比如 Ego's Spark → キスからはじめるエゴイズム）
    if len(res) > 1 and _common_run(name, t0, 4, 16) < 4 and name.lower() not in t0.lower():
        return []
    out = []
    for x in (v.get("titles") or []):
        t = (x.get("title") or "").strip()
        lg = x.get("lang") or ""
        if not t or t.lower() == name.lower():
            continue
        if lg in ("ja", "zh-Hans", "zh-Hant") and (lg, t) not in out:
            out.append((lg, t))
    alt = (v.get("alttitle") or "").strip()
    if alt and alt.lower() != name.lower() and not any(t == alt for _, t in out):
        out.append(("alt", alt))
    out.sort(key=lambda x: {"ja": 0, "zh-Hans": 1, "alt": 2, "zh-Hant": 3}.get(x[0], 4))
    return out


def _vndb_zh(name):
    """VNDB 上这部游戏的中文名（zh-Hans 优先，退 zh-Hant），没有就返回空。
    VNDB 搜中文名基本无效，所以这里 name 一般是日文原名。"""
    if not name:
        return ""
    try:
        d = _vndb("/vn", {"filters": ["search", "=", name],
                          "fields": "id,title,titles.title,titles.lang",
                          "results": 2, "sort": "searchrank"}, timeout=12)
    except Exception:
        return ""
    res = d.get("results") or []
    if not res:
        return ""
    zh = {}
    for x in (res[0].get("titles") or []):
        lg = x.get("lang") or ""
        t = (x.get("title") or "").strip()
        if t and lg in ("zh-Hans", "zh-Hant") and lg not in zh:
            zh[lg] = t
    return zh.get("zh-Hans") or zh.get("zh-Hant") or ""


def probe_patch(name):
    """hit: 1=有汉化/翻译补丁, 0=确认没有, -1=对不上名字（需人工看）

    顺序：先用目录名搜 2DFan；搜不出确定结果时，如果是英文/罗马字名，
    先到 VNDB 查出这部游戏的日文原名，再拿原名搜一遍。
    """
    kw = clean_game_kw(name)
    res = {"name": name, "kw": kw, "hit": 0, "items": [], "note": ""}
    if re.sub(r"[^0-9a-z\u3040-\u30ff\u4e00-\u9fff]", "", kw.lower()) in _KW_GENERIC:
        res["hit"] = 0
        res["note"] = "目录名太笼统，判断不了（猜是主程序名或通用文件夹）"
        return res
    if len(kw) < 2:
        res["hit"] = -1
        res["note"] = "名字太短，没法搜"
        return res

    # 译名候补：英文/罗马字名先去 VNDB 问日文原名（最多多试一个，控制请求数）
    cand = [kw]
    try:
        for lg, t in _vndb_names(kw):
            t = (t or "").strip()
            if t and t not in cand and len(cand) < 2:
                cand.append(t)
                break
    except Exception:
        pass

    best = None      # (patchy, good, used)
    err_hit = False
    for q in cand:
        try:
            rows = s_2dfan(q, max_sub=3)   # 补丁自查只看前 3 个游戏条目，省请求也少挨限流
        except Exception:
            err_hit = True
            continue
        # 失败/被拦不能当成"确认没有"，否则限流一次就会把整批刷成灰色
        if any(str(r.get("status") or "").startswith("error") for r in rows):
            err_hit = True
            continue
        patchy = [r for r in rows
                  if any(t in (r.get("typ") or "") for t in ("翻译", "汉化", "官中"))]
        if not patchy:
            if best is None:
                best = ([], [], q)
            continue
        # 2DFan 的搜索本身就会把中文名模糊对到日文原名（搜"甜蜜同居生活"能搜到
        # 《幼なじみお嬢様とHでヒミツな同棲生活》），所以判断对不对不看字符重合，
        # 看这条补丁挂在哪个游戏条目下 —— 条目名就是日文原名
        all_subs = []
        for r in rows:
            s = (r.get("sub") or "").strip()
            if s and s not in all_subs:
                all_subs.append(s)

        def linked(r):
            sub = (r.get("sub") or "").strip()
            if sub and _common_run(q, sub, 2, 12) >= 2:
                return True      # 条目名和这次用的搜索词有重合字
            # 整站只匹配到这一部时基本就是它 —— 但只对中文/日文名成立。
            # 纯英文包名 2DFan 没索引，会给个毫不相干的条目（My.Pleasure → CrimeRhymeParadox）
            if len(all_subs) == 1 and re.search(r"[\u4e00-\u9fff\u3040-\u30ff]", q):
                return True
            if _common_run(q, r.get("title") or "", 3, 12) >= 3:
                return True      # 兜底：补丁标题本身就对得上
            return False

        good = [r for r in patchy if linked(r)]
        if good:
            best = (patchy, good, q)
            break                    # 已经确定了，不用再试别的名字
        if best is None or not best[1]:
            best = (patchy, [], q)

    if best is None:
        res["hit"] = -1
        res["note"] = "2DFan 没访问成（限流或网络），这一条没查" if err_hit else "没搜到"
        return res

    patchy, good, used = best
    if not patchy:
        res["hit"] = 0
        res["note"] = "2DFan 上没有翻译/汉化类条目"
        return res

    pick = good if good else patchy
    res["items"] = [{"typ": r.get("typ"), "title": r.get("title"), "link": r.get("link"),
                     "size": r.get("size"), "date": r.get("date"),
                     "sub": r.get("sub") or "", "cover": r.get("cover") or "",
                     "sid": r.get("sid") or ""} for r in pick[:4]]
    if good:
        res["hit"] = 1
        hit_subs = []
        for r in good:
            s = (r.get("sub") or "").strip()
            if s and s not in hit_subs:
                hit_subs.append(s)
        sub_hit = hit_subs[0] if hit_subs else ""
        # 有中文名就用中文名打头，日文原名放括号里，一眼知道对到哪部
        zh = _vndb_zh(sub_hit) if sub_hit else ""
        if zh and zh != sub_hit:
            extra = "（对象：%s（%s））" % (zh, sub_hit)
        else:
            extra = ("（对象：%s）" % sub_hit) if sub_hit else ""
        # 用了译名才搜到的话，说明白，不然用户不知道这个名字哪来的
        via = ("　·　经 VNDB 译名「%s」" % used) if used and used != kw else ""
        res["note"] = "命中 %d 条翻译/汉化补丁%s%s" % (len(good), extra, via)
    else:
        res["hit"] = -1
        near = (pick[0].get("sub") or "") if pick else ""
        zh = _vndb_zh(near) if near else ""
        near_txt = ("%s（%s）" % (zh, near)) if (zh and zh != near) else near
        res["note"] = ("有补丁，但最接近的是「%s」，不确定是不是这款" % near_txt) if near_txt \
            else "有翻译类条目，但对不上是这款游戏（多半是中日文名差异）"
    return res

NET_PATTERNS = [
    r"https://mega\.nz/[^\"'<\s)]+",
    r"https?://pan\.baidu\.com/s/[^\"'<\s)]+",
    r"https?://115\.com/s/[^\"'<\s)]+",
    r"https?://(?:www\.)?aliyundrive\.com/s/[^\"'<\s)]+",
    r"https?://(?:www\.)?lanzou[a-z]?\.com/[^\"'<\s)]+",
    r"https?://(?:www\.)?googoo[a-z]*\.com/[^\"'<\s)]+",
]


def get_download(target):
    """进 2DFan 下载页，同时提取：网盘外链 / 站内积分下载表单"""
    url = target if "://" in target else "https://2dfan.com/downloads/" + target.strip()
    try:
        html = fetch(url)
    except Exception as e:
        return {"url": url, "error": type(e).__name__}
    if "登录下载" in html or "登录后查看" in html:
        return {"url": url, "error": "未登录或登录态失效"}

    title = ""
    m = re.search(r"<title>([^<]+)</title>", html)
    if m:
        title = re.sub(r"\s+", " ", m.group(1)).strip()

    size = ""
    m4 = re.search(r'<span class="download-info-value">\s*([^<]{1,40})\s*</span>', html)
    if m4:
        size = m4.group(1).strip()

    links = []
    for u in get_primary_links(html):
        if u not in links:
            links.append(u)
    for pat in NET_PATTERNS:
        for m2 in re.finditer(pat, html):
            u = m2.group(0).rstrip(".,;")
            if u not in links:
                links.append(u)

    password = None
    for m3 in re.finditer(
            r"(?:解压密码|密码|提取码|PASSWORD|pass)[：:]\s*([A-Za-z0-9!@#$%^&*_\-]{3,24})", html):
        password = m3.group(1)
        break

    # 所属游戏（面包屑 /subjects/<sid>），部署时用来认领目标目录
    sid, sname = "", ""
    for m5 in re.finditer(r'href="/subjects/(\d+)"[^>]*>\s*([^<]{1,150})\s*<', html):
        if m5.group(2).strip():
            sid, sname = m5.group(1), m5.group(2).strip()
            break

    buy = None
    mb = re.search(
        r'<form class="buy-download-form" method="post" action="([^"]+)">'
        r'<button[^>]*>([^<]+)</button>'
        r'<input type="hidden" name="authenticity_token" value="([^"]*)"',
        html, re.S)
    if mb:
        c = re.search(r"(\d+)", mb.group(2))
        buy = {"action": mb.group(1), "label": re.sub(r"\s+", " ", mb.group(2)).strip(),
               "cost": int(c.group(1)) if c else None, "token": mb.group(3)}

    if not links and not buy:
        return {"url": url, "error": "无网盘链接、无站内表单（可能需登录或资源失效）"}
    return {"url": url, "title": title, "size": size, "links": links,
            "password": password, "buy": buy,
            "subject_sid": sid, "subject_name": sname}


def format_download(d):
    if d.get("error"):
        return "下载页: %s\n  错误: %s" % (d.get("url", ""), d["error"])
    out = ["下载页: " + d.get("url", "")]
    if d.get("title"):
        out.append("标题  : " + d["title"])
    if d.get("size"):
        out.append("大小  : " + d["size"])
    if d.get("links"):
        out.append("[方式一] 直链/网盘:")
        for u in d["links"]:
            out.append("   " + u)
        if d.get("password"):
            out.append("   密码: " + d["password"])
    if d.get("buy"):
        b = d["buy"]
        out.append("[方式二] 站内下载: %s" % b["label"])
        out.append("   POST https://2dfan.com" + b["action"])
        out.append("   积分: %s   token已获取" % (b["cost"] if b["cost"] is not None else "?"))
    return "\n".join(out)


def get_primary_links(html):
    """页面里 download-btn 的真实下载地址（含短期签名 st=）"""
    out = []
    for m in re.finditer(r'<a class="[^"]*\bdownload-btn\b[^"]*"[^>]*href="([^"]+)"', html):
        u = m.group(1).replace("&amp;", "&")
        if u.startswith("http") and u not in out:
            out.append(u)
    return out


def buy_download(target):
    """0 积分则自动购买并拿直连；>0 积分直接放弃，不扣费"""
    d = get_download(target)
    if d.get("error"):
        return {"url": d.get("url", ""), "error": d["error"]}
    url = d["url"]
    html = fetch(url)
    links = get_primary_links(html)
    if not links and d.get("buy"):
        if d["buy"]["cost"] and d["buy"]["cost"] > 0:
            return {"url": url, "error": "需 %d 积分，已跳过（未扣费）" % d["buy"]["cost"]}
        r = http_request("POST", "https://2dfan.com" + d["buy"]["action"],
                         data={"authenticity_token": d["buy"]["token"], "verify": "cf"},
                         proxy=PROXY_ON, timeout=TIMEOUT)
        links = get_primary_links(_decode(r))
        if not links:
            links = get_primary_links(fetch(url))
    if not links:
        return {"url": url, "error": "未拿到直连（可能风控/资源失效）"}
    # 站内直链优先；mega.nz 在国内基本连不上，排到最后免得白等
    links.sort(key=lambda u: 2 if "mega.nz" in u else 0)
    return {"url": url, "title": d.get("title", ""), "size": d.get("size", ""),
            "password": d.get("password", ""), "links": links,
            "subject_sid": d.get("subject_sid", ""), "subject_name": d.get("subject_name", "")}


MANIFEST_PATH = os.path.join(HERE, "补丁下载", "下载清单.json")


def record_download(path, patch_title, password="", sid="", game="", size_bytes=0, source=""):
    """把下载记进清单：以后部署时能按“哪个游戏的汉化”来选，而不是只剩最后一次"""
    try:
        entries = []
        if os.path.exists(MANIFEST_PATH):
            with open(MANIFEST_PATH, encoding="utf-8") as f:
                entries = json.load(f)
            if not isinstance(entries, list):
                entries = []
        norm = os.path.normcase(os.path.abspath(path))
        entries = [e for e in entries
                   if os.path.normcase(os.path.abspath(e.get("path") or "")) != norm]
        entries.insert(0, {"path": path, "file": os.path.basename(path),
                           "game": game or "", "sid": str(sid or ""),
                           "patch": patch_title or "", "password": password or "",
                           "size": size_bytes, "source": source or "",
                           "time": time.strftime("%Y-%m-%d %H:%M")})
        os.makedirs(os.path.dirname(MANIFEST_PATH), exist_ok=True)
        with open(MANIFEST_PATH, "w", encoding="utf-8") as f:
            json.dump(entries[:60], f, ensure_ascii=False, indent=1)
        return True
    except Exception:
        return False


def save_file(link, name_hint, outdir, password=None):
    os.makedirs(outdir, exist_ok=True)
    r = SESSION.get(link, timeout=120, stream=True)
    r.raise_for_status()
    cd = r.headers.get("Content-Disposition", "") or ""
    fn = None
    m = re.search(r"filename\*?=(?:UTF-8''|\")?([^\";]+)", cd)
    if m:
        fn = urllib.parse.unquote(m.group(1).strip())
    if not fn:
        base = re.sub(r"[<>:\"/\\|?*\s]", "_", (name_hint or "download").strip())[:80]
        ext = ""
        m_ext = re.search(r"\.(rar|zip|7z|exe|iso|bin|msi|tar|gz)(?:[?\s%]|$)", link, re.I)
        if m_ext:
            ext = "." + m_ext.group(1).lower()
        fn = base + (ext or ".bin")
    path = os.path.join(outdir, fn)
    with open(path, "wb") as f:
        for chunk in r.iter_content(65536):
            if chunk:
                f.write(chunk)
    try:
        with open(os.path.join(outdir, ".last.json"), "w", encoding="utf-8") as f:
            json.dump({"path": path, "name": fn, "title": name_hint or "",
                       "password": password or ""}, f, ensure_ascii=False)
    except Exception:
        pass
    return path, os.path.getsize(path)


def dump(rows, path):
    cols = ["site", "typ", "size", "date", "title", "link", "status", "sid"]
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write("\t".join(cols) + "\n")
        for r in rows:
            f.write("\t".join(str(r.get(c, "")) for c in cols) + "\n")


def report_login():
    print("=== 登录态 ===")
    names = ["2DFan"] + [s["name"] for s in load_sites()] + ["贴吧"]
    for name in names:
        if name.startswith("南+"):
            site = next((x for x in load_sites() if x.get("name") == name), {})
            purl = proxy_url_if_up()
            proto = ("SOCKS5" if (purl or "").startswith("socks5") else "HTTP") if purl else ""
            if site.get("skip"):
                print("  %-16s %s  %s" % (name, "限浏览",
                      "注册已关闭，只能开页看，搜不了" + ("（可走加速器 %s）" % proto if purl else "")))
            elif purl:
                proto = "SOCKS5" if purl.startswith("socks5") else "HTTP"
                note = "已走加速器（%s）" % proto
                ok, detail = check_site(name)
                if ok:
                    print("  %-16s %s  %s  %s" % (name, "OK  ", note, detail))
                else:
                    print("  %-16s %s  %s" % (name, "需登录", note + "，搜索要账号权限"))
            else:
                print("  %-16s %s  %s" % (name, "不通", "被墙，先开加速器"))
            continue
        if name == "贴吧":
            ok, note = check_tieba()
        else:
            ok, note = check_site(name)
        mark = "OK  " if ok else ("失效" if ok is False else "未知")
        if ok is None and note.startswith("无探活"):
            mark, note = "免登", "-"
        print("  %-16s %s  %s" % (name, mark, note))


def main():
    ensure_proxy_cfg_file()
    args = sys.argv[1:]
    q = None
    dl_target = None
    buy_target = None
    do_similar = "--similar" in args
    do_check = "--check" in args
    sub_sid = None
    gg_q = None
    disc_q = None
    disc_src = "all"
    browse_q = None
    browse_order = "score"
    browse_human = False
    site_add_file = None
    site_del = None
    site_test = None
    sites_on_file = None
    probe_name = None
    cookie_arg = None
    import_site = None
    import_file = None
    import_overwrite = False
    export_site = None
    export_fmt = "json"
    export_out = None
    sites_export = None
    sites_import = None
    sites_import_mode = "skip"
    sites_enable_new = False
    sub_add = None
    sub_update_all = False
    i = 0
    while i < len(args):
        a = args[i]
        if a == "--cookie" and i + 1 < len(args):
            cookie_arg = args[i + 1]
            i += 2
            continue
        if a == "--dl" and i + 1 < len(args):
            dl_target = args[i + 1]
            i += 2
            continue
        if a == "--buy" and i + 1 < len(args):
            buy_target = args[i + 1]
            i += 2
            continue
        if a == "--sub" and i + 1 < len(args):
            sub_sid = args[i + 1]
            i += 2
            continue
        if a == "--gg" and i + 1 < len(args):
            gg_q = args[i + 1]
            i += 2
            continue
        if a == "--discover-all" and i + 1 < len(args):
            disc_q = args[i + 1]
            i += 2
            continue
        if a == "--src" and i + 1 < len(args):
            disc_src = (args[i + 1] or "all").lower()
            i += 2
            continue
        if a == "--browse" and i + 1 < len(args):
            browse_q = args[i + 1]
            i += 2
            continue
        if a == "--order" and i + 1 < len(args):
            browse_order = (args[i + 1] or "score").lower()
            i += 2
            continue
        if a == "--add-site-file" and i + 1 < len(args):
            site_add_file = args[i + 1]
            i += 2
            continue
        if a == "--del-site" and i + 1 < len(args):
            site_del = args[i + 1]
            i += 2
            continue
        if a == "--test-site" and i + 1 < len(args):
            site_test = args[i + 1]
            i += 2
            continue
        if a == "--save-sites-on" and i + 1 < len(args):
            sites_on_file = args[i + 1]
            i += 2
            continue
        if a == "--probe-patch" and i + 1 < len(args):
            probe_name = args[i + 1]
            i += 2
            continue
        if a == "--import-cookie" and i + 2 < len(args):
            import_site = args[i + 1]
            import_file = args[i + 2]
            i += 3
            continue
        if a == "--overwrite":
            import_overwrite = True
            i += 1
            continue
        if a == "--export-cookie" and i + 1 < len(args):
            export_site = args[i + 1]
            i += 2
            continue
        if a == "--format" and i + 1 < len(args):
            export_fmt = (args[i + 1] or "json").lower()
            i += 2
            continue
        if a == "--out" and i + 1 < len(args):
            export_out = args[i + 1]
            i += 2
            continue
        if a == "--export-sites" and i + 1 < len(args):
            sites_export = args[i + 1]
            i += 2
            continue
        if a == "--import-sites" and i + 1 < len(args):
            sites_import = args[i + 1]
            i += 2
            continue
        if a == "--import-mode":
            # --import-mode 后面没跟值（比如 PowerShell 传空串会把空参数整个丢掉），
            # 也当成「模式非法」报出来，别静默按默认 skip 跑。
            if i + 1 >= len(args):
                print("导入模式缺值，只支持：%s" % " / ".join(SITE_IMPORT_MODES))
                return
            # 别用 (值 or "skip")：空串会被悄悄换成 skip，用户以为选了别的模式
            sites_import_mode = (args[i + 1] or "").strip().lower()
            # 模式拼错要当场说清楚，不要静默按 skip 跑完再报「导入完成」
            if sites_import_mode not in SITE_IMPORT_MODES:
                print("导入模式 %r 无效，只支持：%s" % (
                    sites_import_mode, " / ".join(SITE_IMPORT_MODES)))
                return
            i += 2
            continue
        if a == "--enable-new":
            sites_enable_new = True
            i += 1
            continue
        if a == "--add-subscription" and i + 1 < len(args):
            sub_add = args[i + 1]
            i += 2
            continue
        if a == "--update-subscriptions":
            sub_update_all = True
            i += 1
            continue
        if a == "--human":
            browse_human = True
            i += 1
            continue
        if not a.startswith("--") and q is None:
            q = a
        i += 1
    if q is None:
        q = "俺と二人の甘々ご奉仕"

    # 导入 cookie：纯文件操作，提前到加载登录态之前，避免载入日志混进返回结果
    if import_site and import_file:
        try:
            status, msg = import_cookie_to_site(import_site, import_file, overwrite=import_overwrite)
        except Exception as e:
            status, msg = "error", "导入失败：%s" % e
        print(msg)
        return

    # 备份导出 cookie：纯文件操作，同样提前
    if export_site:
        try:
            status, msg = export_cookie_from_site(export_site, export_fmt, export_out)
        except Exception as e:
            status, msg = "error", "导出失败：%s" % e
        print(msg)
        return

    if sites_export:
        try:
            n = export_sites_file(sites_export)
            print("已导出 %d 个站点（不含 cookie、耗时和本机勾选状态）-> %s" % (n, sites_export))
        except Exception as e:
            print("导出站点失败：%s" % e)
        return

    if sites_import:
        try:
            st = import_sites_file(
                sites_import, mode=sites_import_mode, enable_new=sites_enable_new)
            print("导入完成：新增 %d，更新 %d，跳过同名 %d，无效 %d；当前共 %d 个站。" % (
                st["added"], st["updated"], st["skipped"], st["invalid"], st["total"]))
            for err in st.get("errors", []):
                print("  " + err)
            if st["added"] and not sites_enable_new:
                print("新增站点默认未勾选，确认网址后可在列表里启用或点「全选」。")
        except ValueError as e:
            # 模式非法这类用法错误要说清楚，别混进「导入失败」的笼统说法
            print("导入站点失败：%s" % e)
        except Exception as e:
            print("导入站点失败：%s" % e)
        return

    if sub_add:
        try:
            st = update_subscription(sub_add, enable_new=sites_enable_new)
            title = st.get("feed_name") or "订阅源"
            print("订阅「%s」已更新：新增 %d，更新 %d，无效 %d。" % (
                title, st["added"], st["updated"], st["invalid"]))
            if st["added"] and not sites_enable_new:
                print("订阅带来的新站默认未勾选，确认后再启用。")
        except Exception as e:
            print("添加订阅失败：%s" % e)
        return

    if sub_update_all:
        st = update_all_subscriptions(enable_new=sites_enable_new)
        print("订阅更新完成：%d 个源，新增 %d，更新 %d，无效 %d。" % (
            st["feeds"], st["added"], st["updated"], st["invalid"]))
        for err in st.get("errors", []):
            print("  " + err)
        return

    # 代理开关：GUI 右键菜单直接调这两个，不用手改 proxy.json
    if "--proxy-toggle" in args:
        cfg = load_proxy_cfg()
        cfg["enabled"] = not bool(cfg.get("enabled", True))
        save_proxy_cfg(cfg)
        print("代理自动启停: " + ("开" if cfg["enabled"] else "关"))
        return
    if "--proxy-status" in args:
        cfg = load_proxy_cfg()
        live = _first_live_port(cfg)
        raw_port = cfg.get("port") or 0
        print("加速器路径   : %s" % cfg.get("exe"))
        if int(raw_port or 0) > 0 and live == int(raw_port):
            print("端口         : %s（已连通）" % raw_port)
        elif live:
            print("端口         : 自动检测到 %s" % live)
        elif int(raw_port or 0) > 0:
            print("端口         : %s（尚未监听，启动时会自动找）" % raw_port)
        else:
            print("端口         : 自动检测（启动后在常用端口里找）")
        if live:
            print("协议         : %s" % ("SOCKS5" if (_proxy_scheme(live) or "") == "socks5h" else "HTTP"))
        print("自动启停     : %s" % ("开" if cfg.get("enabled", True) else "关"))
        print("用完关闭     : %s" % ("开" if cfg.get("stop_when_done", True) else "关"))
        print("当前状态     : %s" % ("端口已监听" if live else "端口未监听"))
        st = _load_state()
        if st.get("owner") == "us":
            print("使用中       : %d 个任务共用（由本工具拉起）" % int(st.get("refs") or 0))
        elif live:
            print("使用中       : 客户端是你自己开的，本工具不会去关它")
        return

    loaded = load_all_cookies(cookie_arg)
    if loaded:
        print("已载入登录态: " + "  ".join(
            "%s(%d)" % (os.path.basename(p), n) for p, _d, n in loaded))
    else:
        print("未载入任何 cookie 文件")

    if do_check:
        report_login()
        return

    # ---- 站点清单：界面里的「添加网站」都走这几个入口，不手改 json ----
    if "--sites" in args:
        sites = load_sites()
        p = sites_dump(sites)
        print("已登记 %d 个站 -> %s" % (len(sites), p))
        for s in sites:
            print("  %-18s %s%s" % (s.get("name", "")[:18],
                                    s.get("search_url", ""),
                                    "  (需登录)" if s.get("need_login") else ""))
        return

    if site_add_file:
        try:
            with open(site_add_file, encoding="utf-8") as f:
                new = json.load(f)
        except Exception as e:
            print("读不了新站点文件：%s" % e)
            return
        name = (new.get("name") or "").strip()
        url = (new.get("search_url") or "").strip()
        if not name:
            print("站点名不能为空。")
            return
        if not url:
            print("检索地址不能为空。")
            return
        if "{q}" not in url:
            print("检索地址里要留 {q} 占位（例：https://example.com/search?q={q}）。")
            return
        sites = load_sites()
        if any((s.get("name") or "").strip() == name for s in sites):
            print("已经有同名站点了：%s" % name)
            return
        new["name"] = name
        new["search_url"] = url
        sites.append(new)
        p = save_sites(sites)
        sites_dump(sites)
        print("已添加「%s」-> %s（现在共 %d 个站）" % (name, p, len(sites)))
        return

    if site_del:
        sites = load_sites()
        keep = [s for s in sites if (s.get("name") or "").strip() != site_del.strip()]
        if len(keep) == len(sites):
            print("没找到这个站点：%s" % site_del)
            return
        p = save_sites(keep)
        sites_dump(keep)
        print("已删除「%s」-> %s（还剩 %d 个站）" % (site_del, p, len(keep)))
        return

    if site_test:
        site = None
        for s in load_sites():
            if (s.get("name") or "").strip() == site_test.strip():
                site = s
                break
        if not site:
            print("没找到这个站点：%s" % site_test)
            return
        t0 = time.time()
        rows = s_custom(site, q)
        dt = time.time() - t0
        if rows and not str(rows[0].get("status") or "").startswith(("失败", "跳过", "需登录")):
            sites_all = load_sites()
            for s in sites_all:
                if (s.get("name") or "").strip() == site_test.strip():
                    s["sec"] = round(dt, 1)
            save_sites(sites_all)
        if not rows:
            print("「%s」没返回任何东西。" % site_test)
            return
        print("「%s」返回 %d 条（关键词：%s，耗时 %.1fs）" % (site_test, len(rows), q, dt))
        for r in rows[:8]:
            print("  %-9s %-40s %s" % (r.get("typ", "-"), (r.get("title") or "")[:40],
                                       r.get("status", "")))
        return

    # 界面一次保存多个勾选：文件是 [{"name": "...", "on": true}, ...]
    if sites_on_file:
        try:
            with open(sites_on_file, encoding="utf-8") as f:
                want = json.load(f)
        except Exception as e:
            print("读不了勾选文件：%s" % e)
            return
        m = {}
        for it in want:
            n = (it.get("name") or "").strip()
            if n:
                m[n] = bool(it.get("on"))
        sites = load_sites()
        changed = []
        for s in sites:
            n = (s.get("name") or "").strip()
            if n in m and (s.get("on") is not False) != m[n]:
                s["on"] = m[n]
                changed.append(n)
        if changed:
            save_sites(sites)
        sites_dump(sites)
        on_n = sum(1 for s in sites if s.get("on") is not False)
        print("已保存勾选：改了 %d 个（现在启用 %d/%d 个站）" % (len(changed), on_n, len(sites)))
        return

    # 查这一个名字在 2DFan 上有没有现成的汉化/翻译补丁，输出 JSON 给界面用
    if probe_name:
        r = probe_patch(probe_name)
        print(json.dumps(r, ensure_ascii=False))
        return

    if "--tags" in args:
        taglist = tags_index(refresh=("--refresh" in args))
        p = os.path.join(HERE, "tags_index.tsv")
        with open(p, "w", encoding="utf-8", newline="") as f:
            f.write("name\tcount\thref\n")
            for t in taglist:
                f.write("%s\t%d\t%s\n" % (t["name"], t["count"], t["href"]))
        print("标签目录 %d 个 -> %s" % (len(taglist), p))
        for t in taglist[:20]:
            print("  %-14s %d" % (t["name"][:14], t["count"]))
        return

    if browse_q:
        # PowerShell 会把空参数丢掉，所以用 all 当「全站」哨兵；
        # 多个标签用 | 分隔（青梅竹马|三角关系），走本地交集
        raw = [x.strip() for x in browse_q.split("|") if x.strip()]
        tags = [x for x in raw if x.lower() not in ("all", "*", "全部", "全站")]
        if len(tags) >= 2:
            rows, u = browse_tags(tags, browse_order, browse_human, verbose=True)
            label = " + ".join(tags)
        else:
            rows, u = browse_tag(tags[0] if tags else "", browse_order, browse_human)
            label = tags[0] if tags else "全站"
        p = os.path.join(HERE, "tag_browse.tsv")
        dump_all(rows, p)
        print("「%s」第 1 页 %d 条 -> %s" % (label, len(rows), p))
        for r in rows:
            print("  %-6s %-30s %s" % (r.get("date", "-"), (r.get("title") or "")[:30], r.get("note", "")))
        return

    if disc_q:
        # 多源找游戏：结果写 similar_games_all.tsv，每行带 site / rel，界面按来源分列
        rows, seeds = discover_all(disc_q, disc_src)
        p = os.path.join(HERE, "similar_games_all.tsv")
        dump_all(rows, p)
        for name, t in seeds:
            if t:
                print("起点（%s）: %s" % (name, str(t)[:60]))
        if not rows:
            print("各源都没有结果。")
            return
        by = {}
        for r in rows:
            by[r["site"]] = by.get(r["site"], 0) + 1
        print("\n%d 条：%s" % (len(rows),
                              " / ".join("%s %d" % (k, v) for k, v in by.items())))
        for r in rows:
            print("  %-7s %-24s %s" % (r["site"], r["rel"][:24], (r["title"] or "")[:46]))
        print("\n结果表 -> %s" % p)
        return

    if "--discover" in args:
        # 以游戏为起点找“别的游戏”：只查 2DFan，结果写 similar_games.tsv，不碰补丁候选表
        rows, seeds = discover_games(q)
        p = os.path.join(HERE, "similar_games.tsv")
        dump(rows, p)
        if not rows:
            print("没有找到同厂 / 同题材的作品。")
            return
        n_brand = len([x for x in rows if x.get("typ") == "同品牌作品"])
        print("\n同厂 / 同题材: %d 条（同品牌 %d / 同标签 %d）" % (
            len(rows), n_brand, len(rows) - n_brand))
        for r in rows:
            print("  %-12s %s" % (r.get("typ", ""), (r.get("title") or "")[:48]))
        print("\n结果表 -> %s" % p)
        return

    if gg_q:
        # GGBases 找本体：BT / 磁力仓库。必须走加速器，但这里不碰系统代理设置
        # （ensure_proxy 会改 HKCU 的 ProxyEnable，端到端拉完不还原，会连累别的联网程序）
        if not proxy_url_if_up():
            print("加速器没起来（点界面上的「⚡ 加速器」查状态）。GGBases 必须走代理，否则连不上。")
            return
        rows, u = gg_search(gg_q)
        p = os.path.join(HERE, "ggbases_hits.tsv")
        dump(rows, p)
        if not rows:
            print("GGBases 没搜到「%s」（站上没有这一作，或关键词太长）。" % gg_q)
            return
        print("GGBases 命中 %d 条：" % len(rows))
        for r in rows:
            print("  %-10s %s" % (r.get("date") or "-", (r.get("title") or "")[:56]))
        print("\n结果表 -> %s" % p)
        return

    if sub_sid:
        # 某个作品页上有哪些可下的东西（本体 / 补丁 / 存档），只列清单
        rows = subject_downloads(sub_sid)
        p = os.path.join(HERE, "subject_downloads.tsv")
        dump(rows, p)
        if not rows:
            print("这个作品页上没有公开的下载条目（可能要更高登录态，或本来就没传资源）。")
            return
        print("作品 sid=%s 的下载条目: %d 条" % (sub_sid, len(rows)))
        for r in rows:
            print("  %-10s %-9s %s" % ((r.get("typ") or "")[:10], r.get("size") or "-",
                                       (r.get("title") or "")[:52]))
        print("\n结果表 -> %s" % p)
        return

    sites_all = load_sites()
    _dirty = False
    # 2DFan / 贴吧 / 各登记站互不依赖，一起并发跑。
    # 串行时一次检索要 4 分钟起步（8 个站各挂满 20 秒超时），并发后约等于最慢的那一站。
    _res = {}

    def _w_dfan():
        t = time.time()
        try:
            _res["dfan"] = (s_2dfan(q), time.time() - t, None)
        except Exception as e:
            _res["dfan"] = ([], 0, e)

    def _w_tieba():
        t = time.time()
        try:
            _res["tieba"] = (s_tieba(q), time.time() - t, None)
        except Exception as e:
            _res["tieba"] = ([], 0, e)

    def _w_sites():
        todo = [s for s in sites_all
                if s.get("name") != "2DFan" and s.get("on") is not False]
        try:
            _res["sites"] = (run_sites_parallel(todo, q), 0, None)
        except Exception as e:
            _res["sites"] = ([], 0, e)

    _ths = []
    for _fn in (_w_dfan, _w_tieba, _w_sites):
        _t = threading.Thread(target=_fn)
        _t.daemon = True
        _t.start()
        _ths.append(_t)
    for _t in _ths:
        _t.join()

    for _k in ("dfan", "tieba", "sites"):
        if _res.get(_k) and _res[_k][2] is not None:
            raise _res[_k][2]

    rows = list(_res.get("dfan", ([], 0, None))[0])
    rows += _res.get("tieba", ([], 0, None))[0]
    _t2d = _res.get("dfan", ([], 0, None))[1]
    _ttb = _res.get("tieba", ([], 0, None))[1]
    for site, got, dt in _res.get("sites", ([], 0, None))[0]:
        rows += got
        # 失败/跳过的不当基准，否则估算会偏低
        bad = bool(got) and str(got[0].get("status") or "").startswith(("失败", "跳过", "需登录"))
        if bad:
            continue
        try:
            old = float(site.get("sec"))
        except (TypeError, ValueError):
            old = None
        # 只在实际耗时变化明显时才回写，避免每跑一次都改文件
        if old is None or abs(dt - old) > 0.8:
            site["sec"] = round(dt, 1)
            _dirty = True
    if _dirty:
        save_sites(sites_all)
        sites_dump(sites_all)
    _tg = load_timing()
    _tg["dfan"] = round(_t2d, 1)
    _tg["tieba"] = round(_ttb, 1)
    save_timing(_tg)

    if do_similar:
        sids = []
        for r in rows:
            if r.get("sid") and r["sid"] not in sids:
                sids.append(r["sid"])
        for sid in sids[:2]:
            brand = get_brand(sid)
            if brand:
                rows += similar_brand(brand, sid)
            have = [x.get("sid") for x in rows if x.get("sid")]
            rows += similar_tag(sid, have, brand)

    print("\n=== 检索: %s ===" % q)
    print("%-16s %-10s %-14s %s" % ("站点", "类型", "状态", "标题"))
    print("-" * 100)
    for r in rows:
        print("%-16s %-10s %-14s %s" % (
            r["site"][:16], r["typ"][:10], r["status"][:14], r["title"][:48]))

    p = os.path.join(HERE, "patch_candidates.tsv")
    dump(rows, p)
    print("\n候选表 -> %s  (%d 条)" % (p, len(rows)))
    if COOKIE_FILES:
        n, notes = save_cookies()
        if notes:
            print("\ncookie 已回写 %d 条: %s" % (n, ", ".join(notes)))

    if dl_target:
        print("\n=== 下载详情 ===")
        print(format_download(get_download(dl_target)))

    if buy_target:
        print("\n=== 购买并下载 ===")
        res = buy_download(buy_target)
        if res.get("error"):
            print("  失败:", res["error"])
        else:
            print("  标题:", res.get("title"))
            print("  大小:", res.get("size"))
            if res.get("subject_name"):
                print("  所属游戏:", res["subject_name"], "(sid %s)" % res.get("subject_sid", ""))
            for u in res["links"]:
                print("  直连:", u[:170])
            outdir = os.path.join(HERE, "补丁下载")
            if all(("mega.nz" in u or "mega.io" in u) for u in res["links"]):
                token = ensure_proxy()
                pr = proxy_url_if_up() if token else None
                try:
                    if not pr:
                        print("  仅有 MEGA 外链，加速器没起来，下不了（点「⚡ 加速器」看看状态）")
                    else:
                        dest, err = mega_download(res["links"][0], outdir, res.get("title"), pr)
                        if err:
                            print("  MEGA 下载失败: " + err)
                        else:
                            sz = os.path.getsize(dest) if os.path.exists(dest) else 0
                            print("  已保存: %s  (%d bytes)" % (dest, sz))
                            try:
                                with open(os.path.join(outdir, ".last.json"), "w", encoding="utf-8") as f:
                                    json.dump({"path": dest, "name": os.path.basename(dest),
                                               "title": res.get("title") or "",
                                               "password": res.get("password") or "",
                                               "game": res.get("subject_name") or "",
                                               "sid": res.get("subject_sid") or ""},
                                              f, ensure_ascii=False)
                            except Exception:
                                pass
                            record_download(dest, res.get("title"), res.get("password"),
                                            res.get("subject_sid"), res.get("subject_name"),
                                            sz, res.get("url"))
                finally:
                    release_proxy(token)
            else:
                try:
                    p, sz = save_file(res["links"][0], res.get("title"), outdir,
                                      password=res.get("password"))
                    print("  已保存: %s  (%d bytes)" % (p, sz))
                    record_download(p, res.get("title"), res.get("password"),
                                    res.get("subject_sid"), res.get("subject_name"),
                                    sz, res.get("url"))
                except Exception as e:
                    print("  落盘失败: %s: %s" % (type(e).__name__, str(e)[:160]))
                    print("  该直连主机不可达（mega.nz 等外站需代理），可点「打开原链接」手动下")


if __name__ == "__main__":
    import traceback
    try:
        main()
    except SystemExit:
        raise
    except Exception:
        # 未捕获异常：完整堆栈落盘 输出\后端错误.txt，同时打到 stdout，避免只留下 Traceback 头
        try:
            os.makedirs(os.path.join(HERE, "输出"), exist_ok=True)
            with open(os.path.join(HERE, "输出", "后端错误.txt"), "w", encoding="utf-8") as f:
                f.write(traceback.format_exc())
        except Exception:
            pass
        traceback.print_exc()
        sys.exit(1)
