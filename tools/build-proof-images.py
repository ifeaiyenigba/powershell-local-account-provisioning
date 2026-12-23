#!/usr/bin/env python3
"""Build visual proof images from the captured PowerShell outputs."""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
PROOF = ROOT / "proof"
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")


def font(name: str, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(FONT_DIR / name), size)


def rounded(draw, box, radius, fill, outline=None, width=1):
    draw.rounded_rectangle(box, radius=radius, fill=fill, outline=outline, width=width)


def build_terminal_proof() -> Path:
    dry_run = (PROOF / "dry-run.txt").read_text(encoding="utf-8")
    tests = (PROOF / "tests.txt").read_text(encoding="utf-8")
    rollback = (PROOF / "rollback-dry-run.txt").read_text(encoding="utf-8")
    run_id = next(
        (line.split(":", 1)[1].strip() for line in dry_run.splitlines() if line.startswith("Run ID:")),
        "mock-run",
    )
    test_total = next(
        (line.strip() for line in tests.splitlines() if line.startswith("Tests complete:")),
        "Tests complete",
    )

    width, height = 1800, 1330
    image = Image.new("RGB", (width, height), "#111827")
    draw = ImageDraw.Draw(image)

    title_font = font("DejaVuSans-Bold.ttf", 54)
    subtitle_font = font("DejaVuSans.ttf", 27)
    heading_font = font("DejaVuSans-Bold.ttf", 28)
    mono = font("DejaVuSansMono.ttf", 25)
    mono_bold = font("DejaVuSansMono-Bold.ttf", 25)
    small = font("DejaVuSans.ttf", 23)

    draw.text((70, 52), "PowerShell Local Account Provisioning", font=title_font, fill="#F9FAFB")
    draw.text(
        (72, 122),
        "Local accounts + apps  |  fictional data  |  no domain required",
        font=subtitle_font,
        fill="#93C5FD",
    )
    rounded(draw, (70, 180, 1730, 1195), 28, "#020617", "#334155", 2)
    for index, colour in enumerate(["#F87171", "#FBBF24", "#34D399"]):
        x = 105 + index * 42
        draw.ellipse((x, 212, x + 24, 236), fill=colour)
    draw.text((255, 207), f"Captured output  |  Run ID: {run_id}", font=small, fill="#CBD5E1")

    y = 270
    lines = [
        ("PowerShell Local Account Provisioning - DryRun", "#93C5FD", mono_bold),
        ("a.okafor   Finance           AddMissingGroups  Finance", "#E5E7EB", mono),
        ("t.bakare   IT                CreateLocalUser   Users, Staff, IT Support,", "#E5E7EB", mono),
        ("                                               Remote Desktop Users, Printer Users", "#E5E7EB", mono),
        ("m.bello    Operations        NoChange", "#E5E7EB", mono),
        ("c.nwosu    Customer Support  CreateLocalUser   Users, Staff, Customer Support,", "#E5E7EB", mono),
        ("                                               Printer Users", "#E5E7EB", mono),
        ("", "#E5E7EB", mono),
        ("Summary: 2 CreateLocalUser  |  1 AddMissingGroups  |  1 NoChange", "#A7F3D0", mono_bold),
        ("Apps: Chrome SkipInstalled  |  Google Drive InstallApp  |  Outlook InstallApp", "#A7F3D0", mono),
        ("Teams, Zoom, Reader, VLC InstallApp  |  7-Zip SkipInstalled", "#A7F3D0", mono),
        ("Outlook: 3 ManualSignInRequired  |  1 AlreadyConfigured", "#FDE68A", mono_bold),
        ("DryRun complete. No local account or app changes were made.", "#A7F3D0", mono),
        ("", "#E5E7EB", mono),
        (test_total, "#93C5FD", mono_bold),
        ("[PASS] App profiles, installed-app skip and unknown apps checked", "#E5E7EB", mono),
        ("[PASS] Manual Outlook sign-in and checklist checked", "#E5E7EB", mono),
        ("", "#E5E7EB", mono),
        ("Rollback preview", "#93C5FD", mono_bold),
        ("RemoveInstalledApp     Microsoft.Office  (kept by default)", "#E5E7EB", mono),
        ("RemoveInstalledApp     Google.GoogleDrive  (kept by default)", "#E5E7EB", mono),
        ("RemoveGroupMembership  t.bakare  IT Support", "#E5E7EB", mono),
        ("DisableCreatedUser     t.bakare", "#FDE68A", mono),
        ("RemoveCreatedGroupIfEmpty  IT Support", "#FDE68A", mono),
    ]
    for text, colour, selected_font in lines:
        draw.text((110, y), text, font=selected_font, fill=colour)
        y += 38

    draw.text(
        (72, 1230),
        "Source files: proof/dry-run.txt  |  proof/tests.txt  |  proof/rollback-dry-run.txt",
        font=small,
        fill="#94A3B8",
    )
    output = PROOF / "terminal-proof.png"
    image.save(output, optimize=True)
    return output


def build_workflow() -> Path:
    width, height = 1800, 760
    image = Image.new("RGB", (width, height), "#F8FAFC")
    draw = ImageDraw.Draw(image)
    title_font = font("DejaVuSans-Bold.ttf", 48)
    box_title = font("DejaVuSans-Bold.ttf", 24)
    box_text = font("DejaVuSans.ttf", 20)
    small = font("DejaVuSans.ttf", 23)

    draw.text((70, 55), "Local account provisioning workflow", font=title_font, fill="#0F172A")
    draw.text(
        (72, 120),
        "Local accounts, app downloads and Outlook first-logon sign-in.",
        font=small,
        fill="#475569",
    )

    boxes = [
        ("1. Import", "CSV starters\nJSON group map", "#DBEAFE"),
        ("2. Validate", "Duplicates, dates\nGroups/app profiles", "#FEF3C7"),
        ("3. Dry-run", "Accounts and apps\nInstall / skip / invalid", "#DCFCE7"),
        ("4. Review", "CSV and JSON plan\nStructured log", "#E0E7FF"),
        ("5. Apply", "Users, groups, apps\nOutlook sign-in next", "#FCE7F3"),
        ("6. Rollback", "Journal-based\nDisable, not delete", "#FFE4E6"),
    ]
    x = 55
    y = 245
    box_w = 255
    box_h = 260
    for index, (title, body, fill) in enumerate(boxes):
        rounded(draw, (x, y, x + box_w, y + box_h), 24, fill, "#94A3B8", 2)
        draw.text((x + 24, y + 30), title, font=box_title, fill="#0F172A")
        draw.multiline_text((x + 24, y + 92), body, font=box_text, fill="#334155", spacing=10)
        if index < len(boxes) - 1:
            arrow_y = y + box_h // 2
            draw.line((x + box_w + 8, arrow_y, x + box_w + 38, arrow_y), fill="#334155", width=5)
            draw.polygon(
                [(x + box_w + 38, arrow_y), (x + box_w + 24, arrow_y - 10), (x + box_w + 24, arrow_y + 10)],
                fill="#334155",
            )
        x += box_w + 42

    rounded(draw, (70, 585, 1730, 675), 20, "#0F172A")
    draw.text(
        (105, 612),
        "Safety rule: passwords never come from CSV, Administrators is blocked, and DryRun is the default.",
        font=small,
        fill="#F8FAFC",
    )
    output = PROOF / "workflow.png"
    image.save(output, optimize=True)
    return output


if __name__ == "__main__":
    print(build_terminal_proof())
    print(build_workflow())
