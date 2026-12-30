"""產生 Resources/AppIcon.icon，可以用 Xcode 附的 Icon Composer 打開修改。
執行：python3 scripts/make_icon.py

鵝的圖形不在 MIT 授權範圍內，請見 README 的授權說明"""
import json
import math
from pathlib import Path

ICON = Path(__file__).resolve().parent.parent / "Resources/AppIcon.icon"
BLUE, ORANGE, WHITE, PALE, EYE = "#1553AE", "#F6A13A", "#FFFFFF", "#DCE8FA", "#17305F"
LINE = 30  # 1024 畫布上的線寬

# 鵝原本面向左，放上去時左右翻轉
BODY = "M112 36C138 36 144 56 139 78C133 112 132 134 140 152C162 142 198 146 226 168C236 172 246 168 252 158C256 206 228 250 166 250C116 250 96 218 103 176C108 146 108 116 100 90C82 74 82 36 112 36Z"
WING = "M152 194C168 178 204 182 216 196C206 220 168 222 152 194Z"


def rounded_triangle(cx, cy, r, corner):
    """尖端朝右的圓角三角形"""
    points = [(cx + r * math.cos(math.radians(a)), cy + r * math.sin(math.radians(a))) for a in (0, 120, 240)]
    path = ""
    for i, point in enumerate(points):
        def toward(other):
            length = math.dist(point, other)
            return tuple(point[k] + (other[k] - point[k]) * corner / length for k in (0, 1))
        start, end = toward(points[i - 1]), toward(points[(i + 1) % 3])
        path += f"{'M' if i == 0 else 'L'}{start[0]:.1f} {start[1]:.1f}Q{point[0]:.1f} {point[1]:.1f} {end[0]:.1f} {end[1]:.1f}"
    return path + "Z"


def goose(x, y, scale):
    width = LINE / scale
    return (
        f'<g transform="translate({x} {y}) scale({-scale} {scale}) translate(-112 -62)">'
        f'<path d="{BODY}" fill="{WHITE}" stroke="{BLUE}" stroke-width="{width:.1f}"/><circle cx="107" cy="60" r="7.5" fill="{EYE}"/>'
        f'<path d="{WING}" fill="{PALE}"/>'
        f'<path d="M105 130Q119 140 134 130" fill="none" stroke="{ORANGE}" stroke-width="{width * 1.35:.1f}"/></g>'
    )


def beak(x, y, r):
    return f'<path d="{rounded_triangle(x, y, r, r * 0.3)}" fill="{ORANGE}" stroke="{BLUE}" stroke-width="{LINE}"/>'


def save(name, body):
    (ICON / "Assets" / f"{name}.svg").write_text(
        '<svg width="1024" height="1024" viewBox="0 0 1024 1024" fill="none" stroke-linecap="round" '
        f'stroke-linejoin="round" xmlns="http://www.w3.org/2000/svg">{body}</svg>\n')


def color(code):
    return {"solid": "srgb:" + ",".join(f"{int(code[i:i + 2], 16) / 255:.5f}" for i in (1, 3, 5)) + ",1.00000"}


(ICON / "Assets").mkdir(parents=True, exist_ok=True)
save("goose", goose(392, 396, 6.2))
save("beak", beak(636, 414, 226))
(ICON / "icon.json").write_text(json.dumps({
    "fill-specializations": [{"value": color(BLUE)}, {"appearance": "dark", "value": color("#0D2A57")}],
    "groups": [{
        # 維持平面風格，不加陰影和反光
        "layers": [{"glass": False, "image-name": f"{name}.svg", "name": name} for name in ("goose", "beak")],
        "shadow": {"kind": "none", "opacity": 0},
        "specular": False,
        "translucency": {"enabled": False, "value": 0},
    }],
    "supported-platforms": {"squares": ["macOS"]},
}, indent=2) + "\n")
print(ICON)
