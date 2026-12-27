#!/usr/bin/env python3
"""
生成 LkzBox 全平台统一极简飞机图标与 4 色系统托盘图标（纯 Python 零外部依赖）。
配色与状态严格对应需求：
- white  (#E2E2E9): 未开启（系统代理与 TUN 均关闭）
- green  (#4ADE80): 仅开启系统代理
- yellow (#FACC15): 仅开启虚拟网卡 (TUN)
- red    (#F87171): 系统代理与虚拟网卡 (TUN) 同时开启
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "icons")
os.makedirs(OUT_DIR, exist_ok=True)


def point_in_poly(x, y, poly):
    inside = False
    n = len(poly)
    j = n - 1
    for i in range(n):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if ((yi > y) != (yj > y)) and (x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi):
            inside = not inside
        j = i
    return inside


def inside_plane(nx, ny):
    """在 [-1, 1] 归一化坐标系中判断点是否在极简向上飞机轮廓内（匹配 Material flight 图标）。"""
    ax = abs(nx)
    # 1. 机身（圆头胶囊）
    if ax <= 0.115 and -0.68 <= ny <= 0.56:
        if ny < -0.56:
            dx = ax
            dy = (ny + 0.56)
            if dx * dx + dy * dy <= 0.115 * 0.115:
                return True
            return False
        return True
    # 2. 主机翼（对称后掠翼）
    wing = [
        (0.08, -0.24),
        (0.76, 0.10),
        (0.76, 0.25),
        (0.08, 0.04),
    ]
    if point_in_poly(ax, ny, wing):
        return True
    # 3. 尾翼
    tail = [
        (0.06, 0.42),
        (0.32, 0.56),
        (0.32, 0.67),
        (0.06, 0.57),
    ]
    if point_in_poly(ax, ny, tail):
        return True
    return False


def inside_rounded_rect(nx, ny, radius=0.38):
    ax, ay = abs(nx), abs(ny)
    lim = 0.96 - radius
    if ax <= lim or ay <= lim:
        return ax <= 0.96 and ay <= 0.96
    dx, dy = ax - lim, ay - lim
    return dx * dx + dy * dy <= radius * radius


def render_rgba(size, fg_rgb, bg_rgba=None):
    """2x2 超采样抗锯齿渲染 RGBA 像素缓冲。"""
    buf = bytearray(size * size * 4)
    r_fg, g_fg, b_fg = fg_rgb
    for y in range(size):
        for x in range(size):
            ar = ag = ab = aa = 0.0
            for sy in (0.25, 0.75):
                for sx in (0.25, 0.75):
                    nx = ((x + sx) / size) * 2.0 - 1.0
                    ny = ((y + sy) / size) * 2.0 - 1.0
                    if inside_plane(nx, ny):
                        ar += r_fg
                        ag += g_fg
                        ab += b_fg
                        aa += 255.0
                    elif bg_rgba is not None and inside_rounded_rect(nx, ny):
                        ar += bg_rgba[0]
                        ag += bg_rgba[1]
                        ab += bg_rgba[2]
                        aa += bg_rgba[3]
            idx = (y * size + x) * 4
            buf[idx] = int(ar / 4.0)
            buf[idx + 1] = int(ag / 4.0)
            buf[idx + 2] = int(ab / 4.0)
            buf[idx + 3] = int(aa / 4.0)
    return bytes(buf)


def encode_png(size, rgba):
    def chunk(tag, data):
        return (
            struct.pack(">I", len(data))
            + tag
            + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = size * 4
    for y in range(size):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )


def write_ico(path, png_items):
    """写入现代 Windows ICO（内嵌 PNG，Vista+ / Win10 / Win11 原生支持）。"""
    count = len(png_items)
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + count * 16
    entries = bytearray()
    blobs = bytearray()
    for size, png_bytes in png_items:
        w = 0 if size >= 256 else size
        h = 0 if size >= 256 else size
        entries.extend(
            struct.pack("<BBBBHHII", w, h, 0, 0, 1, 32, len(png_bytes), offset)
        )
        blobs.extend(png_bytes)
        offset += len(png_bytes)
    with open(path, "wb") as f:
        f.write(header)
        f.write(entries)
        f.write(blobs)


def main():
    # 1. 主应用图标（深色背景 + 纯白飞机）
    bg = (26, 28, 32, 255)  # #1A1C20
    white = (242, 244, 248)
    for sz, name in [(512, "app_icon.png"), (192, "app_icon_192.png")]:
        png = encode_png(sz, render_rgba(sz, white, bg))
        with open(os.path.join(OUT_DIR, name), "wb") as f:
            f.write(png)

    app_ico_items = [(s, encode_png(s, render_rgba(s, white, bg))) for s in (256, 64, 48, 32, 16)]
    write_ico(os.path.join(OUT_DIR, "app_icon.ico"), app_ico_items)

    # 2. 4 色托盘飞机图标（透明底 + 4 种状态色）
    tray_colors = {
        "tray_white": (226, 226, 233),   # 均关闭：白色
        "tray_green": (74, 222, 128),    # 仅系统代理：绿色
        "tray_yellow": (250, 204, 21),   # 仅虚拟网卡 TUN：黄色
        "tray_red": (248, 113, 113),     # 系统代理 + TUN 双开：红色
    }
    for name, rgb in tray_colors.items():
        png64 = encode_png(64, render_rgba(64, rgb, None))
        with open(os.path.join(OUT_DIR, f"{name}.png"), "wb") as f:
            f.write(png64)
        ico_items = [(s, encode_png(s, render_rgba(s, rgb, None))) for s in (64, 32, 16)]
        write_ico(os.path.join(OUT_DIR, f"{name}.ico"), ico_items)

    print("Generated LkzBox airplane icons in", OUT_DIR)


if __name__ == "__main__":
    main()
