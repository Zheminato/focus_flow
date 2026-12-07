"""从原始 PNG 生成 Launcher Icon 所需的派生资源。

产物（原始文件 assets/branding/app_icon.png 保持不变）：
- app_icon_foreground.png  transparent，主体落在 Adaptive Icon 安全区内（约 62%）
- app_icon_legacy.png      米白底 1024 方形，用于旧机型 / 非自适应图标
- app_icon_monochrome.png  单色剪影，用于 Android 13+ themed icon
"""

import os
import sys

from PIL import Image, ImageDraw, ImageFilter

SRC = "assets/branding/app_icon.png"
OUT_DIR = "assets/branding"
CANVAS = 1024


def remove_white_background(img: Image.Image) -> Image.Image:
    """去掉连通的白色背景，返回带柔和 alpha 的 RGBA 图。"""
    rgba = img.convert("RGBA")
    alpha_bbox = rgba.split()[3].getbbox()
    # 原图若已带透明通道且四周确实透明，直接沿用
    if alpha_bbox is not None:
        corner = rgba.getpixel((0, 0))
        if corner[3] < 8:
            print("原图已带透明背景，直接使用 alpha 通道")
            return rgba

    rgb = rgba.convert("RGB")
    filled = rgb.copy()
    # 从四角泛洪填充，只清除与边缘连通的白色，保留番茄内部的高光
    for seed in [(0, 0), (rgb.width - 1, 0), (0, rgb.height - 1),
                 (rgb.width - 1, rgb.height - 1)]:
        ImageDraw.floodfill(filled, seed, (255, 0, 255), thresh=95)

    mask = Image.new("L", rgb.size, 255)
    mask_px = mask.load()
    fill_px = filled.load()
    for y in range(rgb.height):
        for x in range(rgb.width):
            if fill_px[x, y] == (255, 0, 255):
                mask_px[x, y] = 0

    # 背景区域向外膨胀几像素，消掉原图那圈极淡的白色柔光 / 投影。
    # 保持二值 alpha，缩放时由 LANCZOS 负责抗锯齿，避免出现半透明白边。
    mask = mask.filter(ImageFilter.MinFilter(9))
    out = rgba.copy()
    out.putalpha(mask)
    return out


def place(img: Image.Image, scale: float, background=None) -> Image.Image:
    """把主体等比缩放到画布的 scale 比例并居中。"""
    bbox = img.split()[3].getbbox()
    subject = img.crop(bbox)
    target = int(CANVAS * scale)
    ratio = min(target / subject.width, target / subject.height)
    size = (max(1, int(subject.width * ratio)), max(1, int(subject.height * ratio)))
    subject = subject.resize(size, Image.LANCZOS)

    canvas = Image.new("RGBA", (CANVAS, CANVAS), background or (0, 0, 0, 0))
    canvas.alpha_composite(
        subject,
        ((CANVAS - size[0]) // 2, (CANVAS - size[1]) // 2),
    )
    return canvas


def main() -> int:
    if not os.path.exists(SRC):
        print(f"缺少原始 Logo：{SRC}")
        return 1

    src = Image.open(SRC)
    print(f"原始图：{src.mode} {src.size}")
    transparent = remove_white_background(src)

    # Adaptive Icon：flutter_launcher_icons 会给前景加 16% inset，
    # 因此这里让主体占满画布的 88%，经过 inset 后约等于 108dp 画布的 60%，
    # 落在 66dp 的圆形安全区内，圆形 / squircle / 方形遮罩都不会裁切。
    foreground = place(transparent, 0.88)
    foreground.save(f"{OUT_DIR}/app_icon_foreground.png", optimize=True)

    # 应用内品牌展示（关于页 / 设置页）：留出呼吸感，四周留白约 20%
    mark = place(transparent, 0.72)
    mark.save(f"{OUT_DIR}/app_icon_mark.png", optimize=True)

    # 旧版方形图标：主体可以稍微大一些（约 78%）
    legacy = place(transparent, 0.78, background=(247, 245, 239, 255))
    legacy.save(f"{OUT_DIR}/app_icon_legacy.png", optimize=True)

    # 单色剪影（系统会自行上色）
    mono = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
    sil = place(transparent, 0.88)
    alpha = sil.split()[3]
    mono.paste((0, 0, 0, 255), mask=alpha)
    mono.putalpha(alpha)
    mono.save(f"{OUT_DIR}/app_icon_monochrome.png", optimize=True)

    for name in ("app_icon_foreground.png", "app_icon_mark.png",
                 "app_icon_legacy.png", "app_icon_monochrome.png"):
        path = f"{OUT_DIR}/{name}"
        im = Image.open(path)
        print(f"{name}: {im.mode} {im.size} {os.path.getsize(path) // 1024}KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
