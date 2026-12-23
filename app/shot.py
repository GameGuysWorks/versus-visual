"""UZDoom の窓の中身だけを写す（写真と、ffmpeg があれば映像）。窓は、最小化していなければ、ほかの窓に隠れていてもよい。

読み方は wincap.py（本体の tools/previz の写し）。UZDoom の screenshot は、外からの命令では使えない。
"""
import ctypes
import ctypes.wintypes as WT
import struct
import zlib

import wincap

u32 = wincap.u32
ctypes.WinDLL("user32").SetProcessDPIAware()
PROC = ctypes.WINFUNCTYPE(WT.BOOL, WT.HWND, WT.LPARAM)


def window(pid):
    """プロセスの、見えている大きな窓：(窓, 幅, 高さ)。なければ None。"""
    got = []

    def each(h, _l):
        p = WT.DWORD()
        u32.GetWindowThreadProcessId(h, ctypes.byref(p))
        if p.value == pid and u32.IsWindowVisible(h) and not u32.IsIconic(h):
            r = WT.RECT()
            u32.GetClientRect(h, ctypes.byref(r))
            if r.right > 200 and r.bottom > 150:
                got.append((r.right * r.bottom, h, r.right & ~1, r.bottom & ~1))
        return True
    u32.EnumWindows(PROC(each), 0)
    return max(got)[1:] if got else None


def png(path, w, h, bgra):
    rgb = bytearray(w * h * 3)
    rgb[0::3], rgb[1::3], rgb[2::3] = bgra[2::4], bgra[1::4], bgra[0::4]
    raw = b"".join(b"\0" + bytes(rgb[y * w * 3:(y + 1) * w * 3]) for y in range(h))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 3))
                + chunk(b"IEND", b""))


def photo(pid, path):
    """1 枚。撮れたら真。"""
    win = window(pid)
    if not win:
        return False
    g = wincap.Grab(*win)
    b = g.frame()
    g.close()
    if not b or not any(b[::997]):
        return False
    png(path, win[1], win[2], b)
    return True


def film(pid, path, seconds, fps=30):
    """映像（音なし）。ffmpeg が PATH に要る。"""
    import time
    win = window(pid)
    if not win:
        return False
    r = wincap.Recorder(*win, fps, path, ["-c:v", "libx264", "-preset", "fast", "-crf", "18", "-pix_fmt", "yuv420p"])
    time.sleep(seconds)
    n, dup = r.close()
    print(f"{n} 枚（前の画で埋めた {dup}）")
    return n > 0
