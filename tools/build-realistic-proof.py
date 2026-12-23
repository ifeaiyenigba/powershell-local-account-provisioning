#!/usr/bin/env python3
"""Build a realistic Windows workstation proof image from fictional run data.

This is a simulated screenshot-style visual for portfolio presentation. The
account, app and Outlook values come from the captured mock dry-run proof.
"""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "proof" / "windows-workstation-proof.png"
FONT_DIR = Path("/usr/share/fonts/truetype")
W, H = 2560, 1440


def font(path: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / path), size)


SANS = "noto/NotoSans-Regular.ttf"
SANS_BOLD = "noto/NotoSans-Bold.ttf"
MONO = "dejavu/DejaVuSansMono.ttf"
MONO_BOLD = "dejavu/DejaVuSansMono-Bold.ttf"


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def rounded(draw, box, radius, fill, outline=None, width=1):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def shadow(base, box, radius=24, blur=28, offset=(0, 18), alpha=130):
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0, x1, y1 = box
    d.rounded_rectangle(
        (x0 + offset[0], y0 + offset[1], x1 + offset[0], y1 + offset[1]),
        radius=radius,
        fill=(0, 0, 0, alpha),
    )
    base.alpha_composite(layer.filter(ImageFilter.GaussianBlur(blur)))


def text(draw, xy, value, font_path=SANS, size=24, fill="#FFFFFF", anchor=None):
    draw.text(xy, value, font=font(font_path, size), fill=fill, anchor=anchor)


def draw_wallpaper():
    img = Image.new("RGBA", (W, H), (8, 32, 74, 255))
    px = img.load()
    top = (7, 24, 64)
    mid = (10, 74, 128)
    bottom = (21, 133, 166)
    for y in range(H):
        t = y / H
        colour = lerp(top, mid, t * 1.6) if t < 0.62 else lerp(mid, bottom, (t - 0.62) / 0.38)
        for x in range(0, W, 4):
            glow = max(0, 1 - (((x - 1900) / 1250) ** 2 + ((y - 250) / 760) ** 2))
            c = tuple(min(255, int(colour[i] + glow * (34 if i == 2 else 14))) for i in range(3))
            for dx in range(4):
                if x + dx < W:
                    px[x + dx, y] = (*c, 255)

    overlay = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)
    # Soft Windows-like abstract folds.
    d.polygon([(1050, 1440), (1720, 0), (2220, 0), (1680, 1440)], fill=(80, 190, 255, 42))
    d.polygon([(1450, 1440), (2050, 0), (2560, 0), (2050, 1440)], fill=(125, 220, 255, 30))
    d.polygon([(0, 1120), (760, 620), (1180, 1440), (0, 1440)], fill=(0, 20, 55, 52))
    d.ellipse((1580, -360, 2780, 760), fill=(95, 205, 255, 34))
    d.ellipse((-420, 760, 760, 1760), fill=(0, 90, 170, 42))
    img.alpha_composite(overlay.filter(ImageFilter.GaussianBlur(55)))
    return img


def draw_chrome_icon(draw, cx, cy, r):
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill="#FFFFFF")
    draw.pieslice((cx - r, cy - r, cx + r, cy + r), start=200, end=340, fill="#EA4335")
    draw.pieslice((cx - r, cy - r, cx + r, cy + r), start=340, end=95, fill="#FBBC04")
    draw.pieslice((cx - r, cy - r, cx + r, cy + r), start=95, end=200, fill="#34A853")
    draw.ellipse((cx - r * 0.48, cy - r * 0.48, cx + r * 0.48, cy + r * 0.48), fill="#FFFFFF")
    draw.ellipse((cx - r * 0.40, cy - r * 0.40, cx + r * 0.40, cy + r * 0.40), fill="#4285F4")


def draw_drive_icon(draw, cx, cy, s):
    # Simplified Google Drive triangle.
    draw.polygon([(cx - s, cy + s * 0.72), (cx - s * 0.25, cy - s * 0.72), (cx + s * 0.18, cy + s * 0.72)], fill="#34A853")
    draw.polygon([(cx - s * 0.25, cy - s * 0.72), (cx + s * 0.58, cy - s * 0.72), (cx + s, cy + s * 0.72), (cx + s * 0.18, cy + s * 0.72)], fill="#FBBC04")
    draw.polygon([(cx - s, cy + s * 0.72), (cx + s * 0.18, cy + s * 0.72), (cx + s, cy + s * 0.72), (cx + s * 0.58, cy + s * 0.05), (cx - s * 0.58, cy + s * 0.05)], fill="#4285F4")


def draw_outlook_icon(draw, cx, cy, s):
    rounded(draw, (cx - s, cy - s, cx + s, cy + s), int(s * 0.22), "#0F6CBD")
    draw.ellipse((cx - s * 0.58, cy - s * 0.58, cx + s * 0.18, cy + s * 0.58), outline="#FFFFFF", width=max(5, int(s * 0.16)))
    rounded(draw, (cx + s * 0.05, cy - s * 0.42, cx + s * 0.82, cy + s * 0.42), int(s * 0.12), "#DCEEFF")
    draw.line((cx + s * 0.08, cy - s * 0.36, cx + s * 0.45, cy + s * 0.05, cx + s * 0.80, cy - s * 0.36), fill="#0F6CBD", width=max(3, int(s * 0.09)))


def draw_teams_icon(draw, cx, cy, s):
    rounded(draw, (cx - s, cy - s, cx + s, cy + s), int(s * 0.24), "#6264A7")
    text(draw, (cx, cy - 2), "T", SANS_BOLD, int(s * 1.25), "#FFFFFF", anchor="mm")
    draw.ellipse((cx + s * 0.38, cy - s * 0.78, cx + s * 0.92, cy - s * 0.24), fill="#8B8CC7")


def draw_folder_icon(draw, cx, cy, s):
    draw.rounded_rectangle((cx - s, cy - s * 0.55, cx - s * 0.15, cy - s * 0.18), radius=8, fill="#E8A33D")
    draw.rounded_rectangle((cx - s, cy - s * 0.28, cx + s, cy + s * 0.72), radius=10, fill="#FFC24D")
    draw.rectangle((cx - s, cy - s * 0.05, cx + s, cy + s * 0.08), fill="#FFD37A")


def draw_pc_icon(draw, cx, cy, s):
    rounded(draw, (cx - s, cy - s * 0.72, cx + s, cy + s * 0.48), 8, "#DCEEFF", "#7FB3E8", 3)
    draw.rectangle((cx - s * 0.82, cy - s * 0.54, cx + s * 0.82, cy + s * 0.30), fill="#2D7DD2")
    draw.rectangle((cx - s * 0.16, cy + s * 0.48, cx + s * 0.16, cy + s * 0.72), fill="#B8C7D9")
    draw.rectangle((cx - s * 0.48, cy + s * 0.72, cx + s * 0.48, cy + s * 0.84), fill="#8AA0B5")


def draw_bin_icon(draw, cx, cy, s):
    draw.polygon([(cx - s * 0.62, cy - s * 0.45), (cx + s * 0.62, cy - s * 0.45), (cx + s * 0.45, cy + s * 0.82), (cx - s * 0.45, cy + s * 0.82)], fill="#DCE8F5", outline="#8AA0B5")
    draw.rectangle((cx - s * 0.72, cy - s * 0.62, cx + s * 0.72, cy - s * 0.42), fill="#A9BCD0")
    for dx in (-0.28, 0, 0.28):
        draw.line((cx + dx * s, cy - s * 0.25, cx + dx * s * 0.8, cy + s * 0.58), fill="#7C93AA", width=4)


def draw_desktop_icons(img):
    d = ImageDraw.Draw(img)
    icons = [
        ("This PC", draw_pc_icon),
        ("Recycle Bin", draw_bin_icon),
        ("Google Chrome", lambda draw, x, y, s: draw_chrome_icon(draw, x, y, s)),
        ("Google Drive", draw_drive_icon),
        ("Outlook", draw_outlook_icon),
        ("Teams", draw_teams_icon),
        ("Provisioning", draw_folder_icon),
    ]
    x = 78
    y = 72
    for label, painter in icons:
        painter(d, x, y, 34)
        # Label shadow then text, wrapped manually for long names.
        words = label.split()
        lines = [label] if len(label) <= 12 else [" ".join(words[:-1]), words[-1]]
        ly = y + 48
        for line in lines:
            text(d, (x + 1, ly + 1), line, SANS, 19, (0, 0, 0, 170), anchor="ma")
            text(d, (x, ly), line, SANS, 19, "#FFFFFF", anchor="ma")
            ly += 23
        y += 128


def draw_window_controls(draw, x_right, y, colour="#D7DEE8"):
    # Close
    x = x_right - 54
    draw.line((x - 9, y - 9, x + 9, y + 9), fill=colour, width=3)
    draw.line((x + 9, y - 9, x - 9, y + 9), fill=colour, width=3)
    # Maximize
    x = x_right - 118
    draw.rectangle((x - 10, y - 10, x + 10, y + 10), outline=colour, width=3)
    # Minimize
    x = x_right - 182
    draw.line((x - 11, y + 8, x + 11, y + 8), fill=colour, width=3)


def draw_powershell_window(img):
    box = (255, 82, 1845, 1195)
    shadow(img, box, radius=22, blur=34, offset=(0, 22), alpha=145)
    d = ImageDraw.Draw(img)
    rounded(d, box, 22, "#0C0C0C", "#3A4656", 2)
    # Title bar and tab.
    d.rounded_rectangle((box[0], box[1], box[2], box[1] + 58), radius=22, fill="#20242B")
    d.rectangle((box[0], box[1] + 36, box[2], box[1] + 58), fill="#20242B")
    rounded(d, (box[0] + 18, box[1] + 10, box[0] + 430, box[1] + 52), 10, "#11151C")
    rounded(d, (box[0] + 34, box[1] + 18, box[0] + 66, box[1] + 50), 6, "#2673C9")
    text(d, (box[0] + 50, box[1] + 33), ">_", MONO_BOLD, 17, "#FFFFFF", anchor="mm")
    text(d, (box[0] + 78, box[1] + 31), "Windows PowerShell", SANS, 21, "#E6EDF7", anchor="lm")
    text(d, (box[0] + 455, box[1] + 31), "+", SANS, 30, "#CBD5E1", anchor="mm")
    draw_window_controls(d, box[2], box[1] + 30)

    x = box[0] + 34
    y = box[1] + 88
    line_h = 31

    def line(value="", colour="#E6EDF7", bold=False, size=21):
        nonlocal y
        text(d, (x, y), value, MONO_BOLD if bold else MONO, size, colour)
        y += line_h

    line("PS C:\\Provisioning> .\\src\\Invoke-AccountProvisioning.ps1 `", "#FFFFFF")
    line("    -CsvPath .\\samples\\users.sample.csv -Mode DryRun", "#FFFFFF")
    y += 8
    line("PowerShell Local Account Provisioning - DryRun", "#7DD3FC", True, 23)
    line("Run ID: 20261222175642-03def623", "#A7B4C4")
    y += 6
    line("Username   Department        Action            Groups", "#FDE68A", True)
    line("--------   ----------        ------            ------", "#64748B")
    line("a.okafor   Finance           AddMissingGroups  Finance")
    line("t.bakare   IT                CreateLocalUser   Users, Staff, IT Support")
    line("m.bello    Operations        NoChange")
    line("c.nwosu    Customer Support  CreateLocalUser   Users, Staff, Customer Support")
    y += 8
    line("Local groups to create: IT Support, Printer Users, Customer Support", "#A7F3D0")
    y += 8
    line("Application plan", "#7DD3FC", True, 23)
    line("Google Chrome                 Google.Chrome       SkipInstalled", "#CBD5E1")
    line("Google Drive for Desktop      Google.GoogleDrive  InstallApp", "#FFFFFF")
    line("Microsoft 365 Apps / Outlook  Microsoft.Office    InstallApp", "#FFFFFF")
    line("Microsoft Teams               Microsoft.Teams     InstallApp", "#FFFFFF")
    line("Zoom Workplace                Zoom.Zoom           InstallApp", "#FFFFFF")
    line("Adobe Acrobat Reader          Adobe.Acrobat...    InstallApp", "#FFFFFF")
    line("7-Zip                         7zip.7zip           SkipInstalled", "#CBD5E1")
    line("VLC / Notepad++ / VS Code     Profile apps        InstallApp", "#FFFFFF")
    y += 8
    line("Outlook sign-in plan", "#7DD3FC", True, 23)
    line("t.bakare   tunde.bakare@example.com   ManualSignInRequired", "#FDE68A")
    line("m.bello    mariam.bello@example.com   AlreadyConfigured", "#A7F3D0")
    y += 8
    line("DryRun complete. No local account or app changes were made.", "#86EFAC", True)
    line("PS C:\\Provisioning>", "#FFFFFF")

    # Scrollbar.
    rounded(d, (box[2] - 18, box[1] + 92, box[2] - 8, box[3] - 28), 5, "#2A3342")
    rounded(d, (box[2] - 18, box[1] + 110, box[2] - 8, box[1] + 760), 5, "#5B6B80")


def draw_outlook_window(img):
    box = (1745, 235, 2445, 1085)
    shadow(img, box, radius=24, blur=36, offset=(0, 24), alpha=150)
    d = ImageDraw.Draw(img)
    rounded(d, box, 24, "#FFFFFF", "#CBD5E1", 2)
    d.rounded_rectangle((box[0], box[1], box[2], box[1] + 58), radius=24, fill="#F3F6FA")
    d.rectangle((box[0], box[1] + 36, box[2], box[1] + 58), fill="#F3F6FA")
    draw_outlook_icon(d, box[0] + 42, box[1] + 30, 20)
    text(d, (box[0] + 76, box[1] + 30), "Outlook", SANS_BOLD, 22, "#1F2937", anchor="lm")
    draw_window_controls(d, box[2] - 12, box[1] + 30, "#475569")

    cx = (box[0] + box[2]) // 2
    # Microsoft logo.
    lx, ly, s, gap = cx - 34, box[1] + 118, 30, 6
    for dx, dy, colour in [(0, 0, "#F25022"), (1, 0, "#7FBA00"), (0, 1, "#00A4EF"), (1, 1, "#FFB900")]:
        d.rectangle((lx + dx * (s + gap), ly + dy * (s + gap), lx + dx * (s + gap) + s, ly + dy * (s + gap) + s), fill=colour)
    text(d, (cx, ly + 112), "Microsoft", SANS_BOLD, 30, "#374151", anchor="ma")
    text(d, (cx, ly + 178), "Sign in", SANS_BOLD, 44, "#111827", anchor="ma")
    text(d, (cx, ly + 238), "to continue to Outlook", SANS, 24, "#6B7280", anchor="ma")

    field = (box[0] + 82, ly + 315, box[2] - 82, ly + 385)
    rounded(d, field, 8, "#FFFFFF", "#0F6CBD", 3)
    text(d, (field[0] + 22, (field[1] + field[3]) // 2), "tunde.bakare@example.com", SANS, 25, "#111827", anchor="lm")
    text(d, (field[0], field[3] + 34), "Use your work account. Password and MFA stay with you.", SANS, 20, "#6B7280")

    button = (box[2] - 252, field[3] + 92, box[2] - 82, field[3] + 158)
    rounded(d, button, 8, "#0F6CBD")
    text(d, ((button[0] + button[2]) // 2, (button[1] + button[3]) // 2), "Next", SANS_BOLD, 25, "#FFFFFF", anchor="mm")

    # Checklist strip at bottom.
    strip = (box[0] + 58, box[3] - 178, box[2] - 58, box[3] - 58)
    rounded(d, strip, 16, "#EFF6FF", "#BFDBFE", 2)
    text(d, (strip[0] + 26, strip[1] + 24), "First-logon checklist", SANS_BOLD, 23, "#1E3A8A")
    text(d, (strip[0] + 26, strip[1] + 62), "Outlook  •  Google Drive  •  Chrome  •  Teams", SANS, 22, "#334155")


def draw_taskbar(img):
    d = ImageDraw.Draw(img)
    y0 = H - 76
    d.rectangle((0, y0, W, H), fill=(12, 18, 30, 218))
    d.line((0, y0, W, y0), fill=(255, 255, 255, 55), width=1)

    # Start and search.
    cx = W // 2
    start_x = cx - 330
    for dx, dy, colour in [(0, 0, "#4CC2FF"), (1, 0, "#4CC2FF"), (0, 1, "#4CC2FF"), (1, 1, "#4CC2FF")]:
        d.rectangle((start_x + dx * 20, y0 + 18 + dy * 20, start_x + dx * 20 + 16, y0 + 18 + dy * 20 + 16), fill=colour)
    rounded(d, (start_x + 62, y0 + 14, start_x + 330, y0 + 62), 24, (255, 255, 255, 28), (255, 255, 255, 45), 1)
    text(d, (start_x + 92, y0 + 38), "Search", SANS, 21, "#475569", anchor="lm")

    icon_y = y0 + 38
    draw_chrome_icon(d, cx + 80, icon_y, 24)
    draw_drive_icon(d, cx + 150, icon_y, 25)
    draw_outlook_icon(d, cx + 220, icon_y, 24)
    draw_teams_icon(d, cx + 290, icon_y, 24)
    rounded(d, (cx + 338, icon_y - 24, cx + 386, icon_y + 24), 8, "#2673C9")
    text(d, (cx + 362, icon_y), ">_", MONO_BOLD, 20, "#FFFFFF", anchor="mm")
    d.rectangle((cx + 338, H - 5, cx + 386, H - 2), fill="#7DD3FC")

    # Tray.
    text(d, (W - 170, y0 + 24), "19:09", SANS, 21, "#FFFFFF", anchor="ma")
    text(d, (W - 170, y0 + 50), "22/12/2026", SANS, 18, "#DCE8F5", anchor="ma")
    text(d, (W - 300, y0 + 38), "ENG", SANS, 19, "#FFFFFF", anchor="mm")
    # Wi-Fi, sound, battery simplified.
    for i in range(3):
        d.arc((W - 500 - i * 7, y0 + 24 - i * 5, W - 470 + i * 7, y0 + 54 + i * 5), start=205, end=335, fill="#FFFFFF", width=3)
    d.polygon([(W - 450, y0 + 32), (W - 437, y0 + 32), (W - 427, y0 + 24), (W - 427, y0 + 52), (W - 437, y0 + 44), (W - 450, y0 + 44)], fill="#FFFFFF")
    rounded(d, (W - 405, y0 + 27, W - 363, y0 + 50), 5, None, "#FFFFFF", 3)
    d.rectangle((W - 400, y0 + 32, W - 375, y0 + 45), fill="#FFFFFF")


def main():
    img = draw_wallpaper()
    draw_desktop_icons(img)
    draw_powershell_window(img)
    draw_outlook_window(img)

    d = ImageDraw.Draw(img)
    label = "Simulated Windows workstation  •  fictional proof data  •  no domain required"
    rounded(d, (255, 1240, 1245, 1302), 31, (5, 18, 38, 178), (255, 255, 255, 55), 1)
    text(d, (750, 1271), label, SANS_BOLD, 22, "#EAF6FF", anchor="mm")

    draw_taskbar(img)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    img.convert("RGB").save(OUTPUT, quality=95, optimize=True)
    print(OUTPUT)


if __name__ == "__main__":
    main()
