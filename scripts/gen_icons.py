#!/usr/bin/env python3
"""
生成 LkzBox 全平台统一图标与 4 色大尺寸系统托盘图标（纯 Python 零外部依赖）。
1. 主应用图标：1:1 复刻原 AeroBox 风格 —— 纯白圆角底 (#FFFFFF) + 蓝色 (#157BDE) 右上 45° 斜向飞机；
2. 4 色托盘图标：透明底 + 占满画布 ~92% 的饱满大飞机，解决 Windows 托盘图标偏小问题：
   - white  (#E2E2E9): 均关闭
   - green  (#4ADE80): 仅系统代理
   - yellow (#FACC15): 仅虚拟网卡 (TUN)
   - red    (#F87171): 系统代理 + TUN 双开
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "icons")
ANDROID_RES = os.path.join(ROOT, "android", "app", "src", "main", "res")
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


def inside_plane(nx, ny, scale=1.0, angle_deg=0.0):
    """在 [-1, 1] 归一化坐标系中判断点是否在飞机轮廓内，支持缩放与旋转角度。"""
    if angle_deg != 0.0:
        rad = math.radians(-angle_deg)
        c, s = math.cos(rad), math.sin(rad)
        rx = nx * c - ny * s
        ry = nx * s + ny * c
        nx, ny = rx, ry
    nx /= scale
    ny /= scale

    ax = abs(nx)
    # 1. 机身（饱满圆头胶囊）
    if ax <= 0.13 and -0.72 <= ny <= 0.62:
        if ny < -0.58:
            dx = ax
            dy = ny + 0.58
            if dx * dx + dy * dy <= 0.13 * 0.13:
                return True
            return False
        return True
    # 2. 主机翼（对称后掠翼）
    wing = [
        (0.08, -0.25),
        (0.80, 0.12),
        (0.80, 0.28),
        (0.08, 0.06),
    ]
    if point_in_poly(ax, ny, wing):
        return True
    # 3. 尾翼
    tail = [
        (0.06, 0.44),
        (0.35, 0.60),
        (0.35, 0.72),
        (0.06, 0.61),
    ]
    if point_in_poly(ax, ny, tail):
        return True
    return False


def inside_rounded_rect(nx, ny, radius=0.22, bound=0.98):
    if radius <= 0.0:
        return True
    ax, ay = abs(nx), abs(ny)
    lim = bound - radius
    if ax <= lim or ay <= lim:
        return ax <= bound and ay <= bound
    dx, dy = ax - lim, ay - lim
    return dx * dx + dy * dy <= radius * radius


def render_rgba(size, fg_rgb, bg_rgba=None, scale=1.0, angle_deg=0.0, corner_radius=0.22):
    """2x2 超采样抗锯齿渲染 RGBA 像素缓冲，并按飞机几何包围盒精确自动居中。"""
    # 先在 256 级细网格上采样飞机包围盒，计算精确中心偏移量，彻底消除 45° 斜向飞机的视觉偏心
    min_x, max_x = 1.0, -1.0
    min_y, max_y = 1.0, -1.0
    steps = 256
    for j in range(steps):
        ny = (j + 0.5) / steps * 2.0 - 1.0
        for i in range(steps):
            nx = (i + 0.5) / steps * 2.0 - 1.0
            if inside_plane(nx, ny, scale=scale, angle_deg=angle_deg):
                if nx < min_x:
                    min_x = nx
                if nx > max_x:
                    max_x = nx
                if ny < min_y:
                    min_y = ny
                if ny > max_y:
                    max_y = ny
    off_x = (min_x + max_x) * 0.5 if max_x >= min_x else 0.0
    off_y = (min_y + max_y) * 0.5 if max_y >= min_y else 0.0

    buf = bytearray(size * size * 4)
    r_fg, g_fg, b_fg = fg_rgb
    for y in range(size):
        for x in range(size):
            ar = ag = ab = aa = 0.0
            for sy in (0.25, 0.75):
                for sx in (0.25, 0.75):
                    nx = ((x + sx) / size) * 2.0 - 1.0
                    ny = ((y + sy) / size) * 2.0 - 1.0
                    if inside_plane(nx + off_x, ny + off_y, scale=scale, angle_deg=angle_deg):
                        ar += r_fg
                        ag += g_fg
                        ab += b_fg
                        aa += 255.0
                    elif bg_rgba is not None and inside_rounded_rect(nx, ny, radius=corner_radius):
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
    # 1. 主应用图标：原 AeroBox 风格 —— 纯白底 (#FFFFFF) + 蓝色 (#157BDE) 右上 45° 斜向飞机
    #    - PNG (macOS / Linux / Android 旧版回退): 满幅纯白底 (corner_radius=0.0)，交给系统自动裁圆角零缺口；
    #    - ICO (Windows 桌面图标): 紧凑圆角 (corner_radius=0.22)，四边饱满不切边。
    white_bg = (255, 255, 255, 255)
    aero_blue = (21, 123, 222)  # #157BDE
    for sz, name in [(512, "app_icon.png"), (192, "app_icon_192.png")]:
        png = encode_png(
            sz,
            render_rgba(
                sz, aero_blue, white_bg, scale=0.76, angle_deg=45.0, corner_radius=0.0
            ),
        )
        with open(os.path.join(OUT_DIR, name), "wb") as f:
            f.write(png)

    app_ico_items = [
        (
            s,
            encode_png(
                s,
                render_rgba(
                    s, aero_blue, white_bg, scale=0.80, angle_deg=45.0, corner_radius=0.22
                ),
            ),
        )
        for s in (256, 64, 48, 32, 16)
    ]
    write_ico(os.path.join(OUT_DIR, "app_icon.ico"), app_ico_items)

    # 同步更新 Android mipmap 旧版回退 PNG（满幅纯白底，Android 8+ 优先走 mipmap-anydpi-v26 自适应矢量 XML）
    android_mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, sz in android_mipmaps.items():
        dst_dir = os.path.join(ANDROID_RES, folder)
        if os.path.isdir(dst_dir):
            png = encode_png(
                sz,
                render_rgba(
                    sz, aero_blue, white_bg, scale=0.76, angle_deg=45.0, corner_radius=0.0
                ),
            )
            with open(os.path.join(dst_dir, "ic_launcher.png"), "wb") as f:
                f.write(png)

    # 2. 4 色托盘飞机图标：高辨识度彩色圆角背景 + 45° 斜向飞机，在 16x16 任务栏一眼可辨：
    #    - tray_white  (均关闭): 纯白底 (#FFFFFF) + 原版蓝飞机 (#157BDE)
    #    - tray_green  (仅系统代理): 翠绿底 (#16A34A) + 纯白飞机 (#FFFFFF)
    #    - tray_yellow (仅虚拟网卡 TUN): 琥珀黄底 (#EAB308) + 纯白飞机 (#FFFFFF)
    #    - tray_red    (系统代理 + TUN 双开): 鲜红底 (#DC2626) + 纯白飞机 (#FFFFFF)
    pure_white_fg = (255, 255, 255)
    tray_styles = {
        "tray_white": (aero_blue, (255, 255, 255, 255)),
        "tray_green": (pure_white_fg, (22, 163, 74, 255)),
        "tray_yellow": (pure_white_fg, (234, 179, 8, 255)),
        "tray_red": (pure_white_fg, (220, 38, 38, 255)),
    }
    for name, (fg_rgb, bg_rgba) in tray_styles.items():
        png64 = encode_png(
            64, render_rgba(64, fg_rgb, bg_rgba, scale=0.86, angle_deg=45.0)
        )
        with open(os.path.join(OUT_DIR, f"{name}.png"), "wb") as f:
            f.write(png64)
        ico_items = [
            (
                s,
                encode_png(
                    s, render_rgba(s, fg_rgb, bg_rgba, scale=0.86, angle_deg=45.0)
                ),
            )
            for s in (64, 48, 32, 24, 16)
        ]
        write_ico(os.path.join(OUT_DIR, f"{name}.ico"), ico_items)

    print("Generated AeroBox-style blue/white icons & large 4-color tray icons in", OUT_DIR)


if __name__ == "__main__":
    main()
