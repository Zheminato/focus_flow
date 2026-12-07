"""把 assets/branding/icon_serene.svg 转成 Android Launcher 图标资源。

产物：
- res/drawable/ic_serene_foreground.xml   VectorDrawable（矢量前景）
- res/mipmap-anydpi-v26/ic_serene.xml     自适应图标
- res/values/ic_serene_colors.xml         背景色
- res/mipmap-*/ic_serene.png              各密度方形图标（API 21~25 用）

说明：
- 原 SVG 只有 4 条 path，命令是 M / C / Z，没有滤镜、渐变、arc；
- 图形加粗靠 <g> 上的 stroke（stroke-width=6，round join/cap），
  这里连同描边一起写进 VectorDrawable，否则矢量图标会比源稿瘦一圈；
- 原番茄 PNG（app_icon_*.png / mipmap/ic_launcher*）一律不动；
- PNG 由本机 Chrome 无头渲染原 SVG 得到，保证与矢量版本同一份造型。
"""

import os
import re
import subprocess
import sys

SVG = "assets/branding/icon_serene.svg"
RES = "android/app/src/main/res"
CHROME = r"C:\Program Files\Google\Chrome\Application\chrome.exe"

# 自适应图标的安全区：108dp 画布里真正不会被裁掉的只有中间 72dp（66.7%）。
# 真机（EMUI 10）实测只显示中间约 75dp，所以「画布里的占比」和「桌面上看到
# 的占比」差着一个 1.44 倍的放大。想让桌面上图形约占 58%，画布内只应是
# 0.58 / 1.44 ≈ 40%，再除以原 SVG 图形自身的 84% 占比 → 0.48。
# （早先用 0.92 + inset 10%，桌面上几乎占满整块，看着就顶到四边。）
ADAPTIVE_ART_SCALE = 0.48

# 老式方形图标（API 21~25）没有遮罩：图形占画布 58% 左右，四周留 ~21%，
# 与自适应版本的观感对齐（参考稿里图形约占 58%）
LEGACY_ART_RATIO = 0.69

# 图形几何上是居中的，但左边是整块文档、右边只有一朵云，视觉重心偏左，
# 桌面上会显得「整体向左靠」。这里补一个很小的光学偏移（画布宽度的 3%）。
OPTICAL_SHIFT_RATIO = 0.03

# 各密度方形图标边长（dp 48 / 72 / 96 / 144 / 192）
LEGACY_SIZES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}


def read_svg():
    with open(SVG, encoding="utf-8") as f:
        return f.read()


def extract(svg):
    """返回 (paths, style, group_translate_x)。

    style 里带 fill / stroke / stroke-width / linejoin / linecap：
    线稿是靠描边加粗的，只取 fill 会让图标瘦一圈。
    """
    paths = re.findall(r'<path[^>]*d="([^"]+)"[^>]*>', svg)
    style = {"fill": None, "stroke": None, "stroke_width": 0.0,
             "line_join": None, "line_cap": None}
    m = re.search(r'<g[^>]*\bfill="#([0-9A-Fa-f]{6})"', svg)
    if m:
        style["fill"] = m.group(1)
    m = re.search(r'<g[^>]*\bstroke="#([0-9A-Fa-f]{6})"', svg)
    if m:
        style["stroke"] = m.group(1)
    m = re.search(r'<g[^>]*\bstroke-width="([-0-9.]+)"', svg)
    if m:
        style["stroke_width"] = float(m.group(1))
    m = re.search(r'<g[^>]*\bstroke-linejoin="(\w+)"', svg)
    if m:
        style["line_join"] = m.group(1)
    m = re.search(r'<g[^>]*\bstroke-linecap="(\w+)"', svg)
    if m:
        style["line_cap"] = m.group(1)
    translate = 0.0
    m = re.search(r'<g[^>]*transform="translate\(([-0-9.]+)[ ,]', svg)
    if m:
        translate = float(m.group(1))
    return paths, style, translate


def write_vector(paths, style, translate):
    def attrs():
        out = []
        if style["fill"]:
            out.append(f'          android:fillColor="#FF{style["fill"].upper()}"')
        else:
            out.append('          android:fillColor="#00000000"')
        if style["stroke"] and style["stroke_width"] > 0:
            out.append(f'          android:strokeColor="#FF{style["stroke"].upper()}"')
            out.append(f'          android:strokeWidth="{style["stroke_width"]}"')
            if style["line_join"]:
                out.append(f'          android:strokeLineJoin="{style["line_join"]}"')
            if style["line_cap"]:
                out.append(f'          android:strokeLineCap="{style["line_cap"]}"')
        return "\n".join(out)

    body = "\n".join(
        '      <path\n'
        f'{attrs()}\n'
        f'          android:pathData="{p}" />'
        for p in paths
    )
    xml = f'''<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tool/generate_serene_icon.py 从 assets/branding/icon_serene.svg 生成，请勿手改 -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="707"
    android:viewportHeight="707">
  <group
      android:translateX="{round(translate + 707 * OPTICAL_SHIFT_RATIO, 2)}"
      android:scaleX="{ADAPTIVE_ART_SCALE}"
      android:scaleY="{ADAPTIVE_ART_SCALE}"
      android:pivotX="353.5"
      android:pivotY="353.5">
{body}
  </group>
</vector>
'''
    target = os.path.join(RES, "drawable", "ic_serene_foreground.xml")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, "w", encoding="utf-8") as f:
        f.write(xml)
    print("written", target)


def write_adaptive():
    xml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@color/ic_serene_background"/>
  <foreground android:drawable="@drawable/ic_serene_foreground"/>
</adaptive-icon>
'''
    target = os.path.join(RES, "mipmap-anydpi-v26", "ic_serene.xml")
    with open(target, "w", encoding="utf-8") as f:
        f.write(xml)
    print("written", target)

    colors = '''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- 「坐看云起时」图标底色：与 SVG 的白色底一致 -->
    <color name="ic_serene_background">#FFFFFF</color>
</resources>
'''
    target = os.path.join(RES, "values", "ic_serene_colors.xml")
    with open(target, "w", encoding="utf-8") as f:
        f.write(colors)
    print("written", target)


def render_html(svg, size, out_png):
    # 白底铺满画布，但 SVG 只占中间 LEGACY_ART_RATIO 的比例：
    # 老式图标没有遮罩，图形顶边会显得比同屏其它图标大一圈。
    inner = round(size * LEGACY_ART_RATIO)
    scaled = re.sub(r'width="707" height="707"', f'width="{inner}" height="{inner}"', svg, count=1)
    scaled = re.sub(r"<rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>", "", scaled, count=1)
    html = f'''<!doctype html><html><head><meta charset="utf-8">
<style>
  html, body {{ margin:0; padding:0; background:#FFFFFF; }}
  body {{ width:{size}px; height:{size}px; display:flex;
          align-items:center; justify-content:center; overflow:hidden; }}
  svg {{ display:block; position:relative; left:{round(size * OPTICAL_SHIFT_RATIO)}px; }}
</style></head><body>{scaled}</body></html>'''
    tmp = os.path.join(RES, "_serene_tmp.html")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(html)
    out = os.path.abspath(out_png)
    subprocess.run(
        [
            CHROME,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--force-device-scale-factor=1",
            f"--window-size={size},{size}",
            f"--screenshot={out}",
            "file:///" + os.path.abspath(tmp).replace("\\", "/"),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    os.remove(tmp)


def render_mark(svg, size, out_png, line_color=None):
    """应用内展示用的小 Logo：透明底、只留线稿。

    BrandMark 里已经有一圈圆底和留白，这里图形占比可以比桌面图标再大一点，
    否则放在 42dp 的圆里会显得很小。
    """
    inner = round(size * 0.86)
    source = svg
    if line_color:
        # 先把白底矩形去掉再换色，否则它会被一起染成浅色，变成一块盖住线稿的板子
        source = re.sub(
            r'<rect width="100%" height="100%" fill="#FFFFFF"/>', "", source, count=1
        )
        # 深色模式下深灰线稿会糊在背景里，换一份浅色线稿
        source = re.sub(r'(fill|stroke)="#[0-9A-Fa-f]{6}"', rf'\1="#{line_color}"', source)
    scaled = re.sub(r'width="707" height="707"', f'width="{inner}" height="{inner}"', source, count=1)
    scaled = re.sub(r"<rect width=\"100%\" height=\"100%\" fill=\"#FFFFFF\"/>", "", scaled, count=1)
    html = f'''<!doctype html><html><head><meta charset="utf-8">
<style>
  html, body {{ margin:0; padding:0; background:transparent; }}
  body {{ width:{size}px; height:{size}px; display:flex;
          align-items:center; justify-content:center; overflow:hidden; }}
  svg {{ display:block; }}
</style></head><body>{scaled}</body></html>'''
    tmp = os.path.join(RES, "_serene_mark_tmp.html")
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(html)
    out = os.path.abspath(out_png)
    subprocess.run(
        [
            CHROME,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--default-background-color=00000000",
            "--force-device-scale-factor=1",
            f"--window-size={size},{size}",
            f"--screenshot={out}",
            "file:///" + os.path.abspath(tmp).replace("\\", "/"),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    os.remove(tmp)


def main():
    svg = read_svg()
    paths, style, translate = extract(svg)
    if len(paths) < 1:
        sys.exit("SVG 里没找到 path")
    write_vector(paths, style, translate)
    write_adaptive()
    os.makedirs("assets/branding", exist_ok=True)
    render_mark(svg, 512, "assets/branding/app_icon_serene_mark.png")
    render_mark(
        svg, 512, "assets/branding/app_icon_serene_mark_dark.png", line_color="E4EAE6"
    )
    print("rendered assets/branding/app_icon_serene_mark{,_dark}.png 512")

    for density, size in LEGACY_SIZES.items():
        target = os.path.join(RES, f"mipmap-{density}", "ic_serene.png")
        os.makedirs(os.path.dirname(target), exist_ok=True)
        render_html(svg, size, target)
        print("rendered", target, size)


if __name__ == "__main__":
    main()
