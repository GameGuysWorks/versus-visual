"""窓の中だけを録る：Windows の PrintWindow で窓の中身を読み、決まった枚数／秒で ffmpeg に渡す。

画面を録る gdigrab・ddagrab と違い、ほかの窓やスタートメニューが重なっても写らない。窓は見えている（最小化していない）こと。
vsdemo.py が使う。1 枚だけ撮って確かめるのは：py tools/previz/wincap.py <プロセスの番号> <書く PNG>
"""
import ctypes
import ctypes.wintypes as WT
import subprocess
import sys
import threading
import time

u32 = ctypes.WinDLL("user32")
g32 = ctypes.WinDLL("gdi32")
PW_CLIENTONLY, PW_RENDERFULLCONTENT = 1, 2

u32.GetDC.restype = WT.HDC
u32.GetDC.argtypes = [WT.HWND]
u32.ReleaseDC.argtypes = [WT.HWND, WT.HDC]
u32.PrintWindow.argtypes = [WT.HWND, WT.HDC, WT.UINT]
g32.CreateCompatibleDC.restype = WT.HDC
g32.CreateCompatibleDC.argtypes = [WT.HDC]
g32.CreateDIBSection.restype = WT.HBITMAP
g32.CreateDIBSection.argtypes = [WT.HDC, ctypes.c_void_p, WT.UINT, ctypes.POINTER(ctypes.c_void_p), WT.HANDLE, WT.DWORD]
g32.SelectObject.restype = WT.HGDIOBJ
g32.SelectObject.argtypes = [WT.HDC, WT.HGDIOBJ]
g32.DeleteObject.argtypes = [WT.HGDIOBJ]
g32.DeleteDC.argtypes = [WT.HDC]


class BMIH(ctypes.Structure):
    _fields_ = [("biSize", WT.DWORD), ("biWidth", WT.LONG), ("biHeight", WT.LONG), ("biPlanes", WT.WORD), ("biBitCount", WT.WORD),
                ("biCompression", WT.DWORD), ("biSizeImage", WT.DWORD), ("biXPelsPerMeter", WT.LONG), ("biYPelsPerMeter", WT.LONG),
                ("biClrUsed", WT.DWORD), ("biClrImportant", WT.DWORD)]


class Grab:
    """窓 h の中（幅 w、高さ hh）を BGRA で読む"""

    def __init__(self, h, w, hh):
        self.h, self.w, self.hh = h, w, hh
        dc = u32.GetDC(None)
        self.dc = g32.CreateCompatibleDC(dc)
        bi = BMIH(ctypes.sizeof(BMIH), w, -hh, 1, 32, 0, 0, 0, 0, 0, 0)
        self.bits = ctypes.c_void_p()
        self.bmp = g32.CreateDIBSection(dc, ctypes.byref(bi), 0, ctypes.byref(self.bits), None, 0)
        u32.ReleaseDC(None, dc)
        if not self.bmp:
            raise OSError("CreateDIBSection")
        self.old = g32.SelectObject(self.dc, self.bmp)

    def frame(self):
        """1 枚。窓がなくなっていれば None"""
        if not u32.PrintWindow(self.h, self.dc, PW_CLIENTONLY | PW_RENDERFULLCONTENT):
            return None
        g32.GdiFlush()
        return ctypes.string_at(self.bits, self.w * self.hh * 4)

    def close(self):
        g32.SelectObject(self.dc, self.old)
        g32.DeleteObject(self.bmp)
        g32.DeleteDC(self.dc)


class Recorder:
    """窓を fps 枚／秒で録り、ffmpeg の引数 enc で path に書く。PrintWindow は 1 枚に約 30 ms かかる（DWM の画面の更新を待つ）ので、
    THREADS 本で順に読み、番号の順に渡す。間に合わなかった枚は前の画で埋め、時計から外れない"""
    THREADS = 3

    def __init__(self, h, w, hh, fps, path, enc):
        self.args, self.fps = (h, w, hh), fps
        self.stop_ev, self.n, self.dup = threading.Event(), 0, 0
        self.got, self.cv = {}, threading.Condition()
        self.p = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-video_size", f"{w}x{hh}",
                                   "-framerate", str(fps), "-i", "-", *enc, path], stdin=subprocess.PIPE)
        self.t0 = time.perf_counter() + 0.05
        self.ts = [threading.Thread(target=self._grab, args=(k,), daemon=True) for k in range(self.THREADS)]
        self.w = threading.Thread(target=self._write, daemon=True)
        for t in self.ts + [self.w]:
            t.start()

    def _grab(self, k):
        g, n = Grab(*self.args), k
        while not self.stop_ev.is_set():
            d = self.t0 + n / self.fps - time.perf_counter()
            if d > 0:
                time.sleep(d)
            late = d < -1.0 / self.fps
            f = None if late else g.frame()
            with self.cv:
                self.got[n] = f
                self.cv.notify_all()
            n += self.THREADS
        g.close()

    def _write(self):
        last = None
        try:
            while True:
                with self.cv:
                    while self.n not in self.got:
                        if self.stop_ev.is_set() or not self.cv.wait(2.0):
                            return
                    f = self.got.pop(self.n)
                if f is None:
                    self.dup += 1
                    f = last or bytes(self.args[1] * self.args[2] * 4)
                last = f
                self.p.stdin.write(f)
                self.n += 1
        except (BrokenPipeError, OSError) as e:
            print(f"録るのが止まった：{e}", file=sys.stderr)

    def close(self):
        """止めて書き終える → (枚数, 前の画で埋めた枚数)"""
        self.stop_ev.set()
        with self.cv:
            self.cv.notify_all()
        for t in self.ts + [self.w]:
            t.join(5)
        self.p.stdin.close()
        self.p.wait()
        return self.n, self.dup


def main():
    import previz
    win = previz.window_of(int(sys.argv[1]))
    if not win:
        sys.exit("窓が見つからない")
    h, _, _, w, hh = win
    g = Grab(h, w, hh)
    f = g.frame()
    g.close()
    from PIL import Image
    Image.frombuffer("RGBA", (w, hh), f, "raw", "BGRA", 0, 1).convert("RGB").save(sys.argv[2])
    print(w, hh)


if __name__ == "__main__":
    main()
