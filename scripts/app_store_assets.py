#!/usr/bin/env python3
"""Capture real simulator screens and prepare App Store screenshots and creative assets."""

from __future__ import annotations

import argparse
import json
import math
import os
import plistlib
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUTPUT = ROOT / "build" / "app-store-assets"
SCREENSHOTS = ("land", "air", "cards-setup", "cards-study")
SIZES = {
    "phone": ((1179, 2556), (1206, 2622), (2556, 1179), (2622, 1206)),
    "duo": ((1398, 2034), (2007, 2853), (2034, 1398), (2853, 2007)),
    "ipad": ((2048, 2732), (2064, 2752), (2732, 2048), (2752, 2064)),
}
EXTENSIONS = {".png", ".jpg", ".jpeg"}
STATUS_FILE = "weg-screenshot-status.txt"
HEADER_SIZES = ("3840x1646", "5244x2950")
SEARCH_RESULTS_SIZES = ("1920x1280", "3840x2560", "5244x2950")
# Apple's art safe areas: x, y, width, height. The 1920px layout is half scale.
CREATIVE_SAFE_AREAS = {
    (3840, 1646): (1097, 493, 1646, 661),
    (1920, 1280): (418, 382, 1084, 515),
    (3840, 2560): (836, 765, 2168, 1030),
    (5244, 2950): (1921, 660, 1402, 962),
}


def draw_creative_asset(sources: list[Path], destination: Path, size: tuple[int, int]) -> None:
    from PIL import Image, ImageCms, ImageDraw, ImageOps

    width, height = size
    gradient = Image.new("RGB", (1, height))
    for y in range(height):
        blend = y / (height - 1)
        gradient.putpixel(
            (0, y),
            tuple(round(a + (b - a) * blend) for a, b in zip((10, 28, 48), (22, 87, 108))),
        )
    image = gradient.resize(size)
    draw = ImageDraw.Draw(image)
    spacing = max(1, width // 24)
    for x in range(0, width, spacing):
        draw.line((x, 0, x, height), fill=(29, 71, 91), width=2)
    for y in range(0, height, spacing):
        draw.line((0, y, width, y), fill=(29, 71, 91), width=2)

    x, y, safe_width, safe_height = CREATIVE_SAFE_AREAS[size]
    inset = max(1, safe_height // 20)
    gap = inset * 2
    selected = sources[:2]
    slot_width = (safe_width - inset * 2 - gap * (len(selected) - 1)) // len(selected)
    panels = []
    for source in selected:
        with Image.open(source) as opened:
            screenshot = ImageOps.exif_transpose(opened).convert("RGBA")
            panel = Image.new("RGBA", screenshot.size, "white")
            panel.alpha_composite(screenshot)
            panel = ImageOps.contain(
                panel.convert("RGB"), (slot_width, safe_height - inset * 2),
                method=Image.Resampling.LANCZOS,
            )
        panels.append(panel)
    group_width = sum(panel.width for panel in panels) + gap * (len(panels) - 1)
    left = x + (safe_width - group_width) // 2
    for panel in panels:
        top = y + (safe_height - panel.height) // 2
        border = max(1, inset // 4)
        draw.rectangle(
            (left - border, top - border, left + panel.width + border, top + panel.height + border),
            fill=(159, 230, 213),
        )
        image.paste(panel, (left, top))
        left += panel.width + gap
    profile = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    image.save(destination, format="PNG", optimize=True, icc_profile=profile)


def target_size(size: tuple[int, int], family: str) -> tuple[int, int]:
    if size in SIZES[family]:
        return size
    ratio = size[0] / size[1]
    target = min(
        SIZES[family],
        key=lambda candidate: abs(math.log(ratio / (candidate[0] / candidate[1]))),
    )
    if abs(ratio / (target[0] / target[1]) - 1) > 0.01:
        raise ValueError(
            f"{family} screenshot {size[0]}x{size[1]} has an unsupported aspect "
            f"ratio. Supply a real {family} screenshot with one of these sizes "
            f"(or the same proportions): {SIZES[family]}"
        )
    return target


def generate_assets(
    screenshot_dirs: dict[str, Path], output_dir: Path, locale: str, *,
    header_size: str = HEADER_SIZES[0],
    search_results_size: str = SEARCH_RESULTS_SIZES[0],
) -> list[Path]:
    from PIL import Image, ImageOps

    if not screenshot_dirs:
        raise ValueError("Provide at least one screenshot directory.")
    if not locale or locale in {".", ".."} or "/" in locale or "\\" in locale:
        raise ValueError("Locale must be a single directory name, such as en-US.")
    if header_size not in HEADER_SIZES or search_results_size not in SEARCH_RESULTS_SIZES:
        raise ValueError("Unsupported header or search-results size.")

    # Validate every input before publishing any output.
    sources: list[tuple[str, Path, tuple[int, int]]] = []
    for family, directory in screenshot_dirs.items():
        if not directory.is_dir():
            raise ValueError(f"Screenshot directory does not exist: {directory}")
        paths = sorted(
            (p for p in directory.iterdir() if p.is_file() and p.suffix.lower() in EXTENSIONS),
            key=lambda p: p.name.casefold(),
        )
        if not 1 <= len(paths) <= 10:
            raise ValueError(f"Provide 1 to 10 {family} screenshots; found {len(paths)}.")
        for path in paths:
            with Image.open(path) as opened:
                image = ImageOps.exif_transpose(opened)
                sources.append((family, path, target_size(image.size, family)))

    locale_dir = output_dir / locale
    generated: list[Path] = []
    with tempfile.TemporaryDirectory(prefix="app-store-images-") as temporary:
        staged = Path(temporary)
        for family in screenshot_dirs:
            (staged / family).mkdir()
        counts = dict.fromkeys(screenshot_dirs, 0)
        for family, source, size in sources:
            counts[family] += 1
            destination = staged / family / f"{counts[family]:02d}.png"
            with Image.open(source) as opened:
                image = ImageOps.exif_transpose(opened).convert("RGBA")
                background = Image.new("RGBA", image.size, "white")
                background.alpha_composite(image)
                image = ImageOps.pad(
                    background.convert("RGB"), size, method=Image.Resampling.LANCZOS,
                    color="white",
                )
                image.save(destination, format="PNG", optimize=True)
            with Image.open(destination) as result:
                if result.size not in SIZES[family] or result.mode != "RGB":
                    raise RuntimeError(f"Invalid generated screenshot: {destination}")

        # Prefer phone UI, then Duo, then iPad, independently of CLI argument order.
        family = next(family for family in SIZES if family in screenshot_dirs)
        panels = sorted((staged / family).iterdir())
        panels = [panels[0], panels[-1]] if len(panels) > 1 else panels
        creative_paths = []
        for name, dimensions in (
            ("header.png", header_size), ("search-results.png", search_results_size),
        ):
            width, height = (int(value) for value in dimensions.split("x"))
            destination = staged / name
            draw_creative_asset(panels, destination, (width, height))
            with Image.open(destination) as result:
                if result.size != (width, height) or result.mode != "RGB":
                    raise RuntimeError(f"Invalid generated creative asset: {destination}")
            creative_paths.append(destination)

        for family in screenshot_dirs:
            destination_dir = locale_dir / family
            destination_dir.mkdir(parents=True, exist_ok=True)
            staged_paths = sorted((staged / family).iterdir())
            expected = {p.name for p in staged_paths}
            # Only these numbered files are owned by this script.
            for index in range(1, 11):
                old = destination_dir / f"{index:02d}.png"
                if old.name not in expected and old.is_file():
                    old.unlink()
            for path in staged_paths:
                destination = destination_dir / path.name
                destination.write_bytes(path.read_bytes())
                generated.append(destination)
        for path in creative_paths:
            destination = locale_dir / path.name
            destination.write_bytes(path.read_bytes())
            generated.append(destination)
    return generated


def run_command(command: list[str], *, env: dict[str, str] | None = None) -> str:
    result = subprocess.run(
        command, cwd=ROOT, env=env, capture_output=True, text=True, check=False,
    )
    if result.returncode:
        raise RuntimeError(
            f"Command failed ({result.returncode}): {' '.join(command)}\n"
            f"{result.stdout}\n{result.stderr}"
        )
    return result.stdout.strip()


def simctl(*arguments: str, env: dict[str, str] | None = None) -> str:
    return run_command(["xcrun", "simctl", *arguments], env=env)


def capture_device(
    udid: str, app: Path, bundle_id: str, destination: Path, startup_wait: float,
) -> None:
    destination.mkdir(parents=True)
    # The caller only supplies freshly created simulators, never a user's device.
    simctl("boot", udid)
    simctl("bootstatus", udid, "-b")
    simctl("ui", udid, "appearance", "light")
    simctl(
        "status_bar", udid, "override", "--time", "9:41", "--dataNetwork", "wifi",
        "--wifiMode", "active", "--wifiBars", "3", "--batteryState", "charged",
        "--batteryLevel", "100",
    )
    simctl("install", udid, str(app))
    container = Path(simctl("get_app_container", udid, bundle_id, "data"))
    status = container / "tmp" / STATUS_FILE
    for index, screen in enumerate(SCREENSHOTS, start=1):
        status.unlink(missing_ok=True)
        env = dict(os.environ, SIMCTL_CHILD_WEG_SCREENSHOT_SCREEN=screen)
        simctl("launch", "--terminate-running-process", udid, bundle_id, env=env)
        deadline = time.monotonic() + 120
        while not status.exists():
            if time.monotonic() >= deadline:
                raise TimeoutError(
                    "App did not load the catalog within 120s. Capture requires "
                    "a Debug build containing the screenshot launch support."
                )
            time.sleep(0.25)
        message = status.read_text(encoding="utf-8")
        if message != "ready":
            raise RuntimeError(f"App could not load screenshot screen: {message}")
        time.sleep(startup_wait)
        path = destination / f"{index:02d}-{screen}.png"
        simctl("io", udid, "screenshot", "--type=png", str(path))
        print(f"Captured {path.name}", flush=True)


def capture_and_generate(args: argparse.Namespace) -> list[Path]:
    device_types = json.loads(simctl("list", "devicetypes", "-j"))["devicetypes"]
    profiles = {
        "phone": args.phone_device_type,
        "ipad": args.ipad_device_type,
        "duo": args.duo_device_type,
    }
    profiles = {family: name for family, name in profiles.items() if name is not None}
    for family, name in profiles.items():
        matches = [d for d in device_types if name in (d["identifier"], d["name"])]
        if len(matches) != 1:
            raise ValueError(
                f"Device type not found or ambiguous for {family}: {name}. "
                "Use `xcrun simctl list devicetypes` to select an installed type."
            )
        profiles[family] = matches[0]["identifier"]
    runtimes = json.loads(simctl("list", "runtimes", "-j"))["runtimes"]
    available = [
        r for r in runtimes if r["isAvailable"] and r["identifier"].startswith(
            "com.apple.CoreSimulator.SimRuntime.iOS-"
        )
    ]
    if args.runtime:
        available = [r for r in available if args.runtime in (r["identifier"], r["name"])]
    if not available:
        raise ValueError("No matching available iOS simulator runtime.")
    runtime = max(available, key=lambda r: tuple(int(p) for p in r["version"].split(".")))

    if args.app:
        app = args.app.expanduser().resolve()
    else:
        derived_data = ROOT / "build" / "app-store-derived-data"
        print("Building Debug simulator app", flush=True)
        run_command([
            "xcodebuild", "-project", str(ROOT / "weg-ios.xcodeproj"),
            "-scheme", "weg-ios", "-configuration", "Debug", "-sdk", "iphonesimulator",
            "-destination", "generic/platform=iOS Simulator",
            "-derivedDataPath", str(derived_data), "CODE_SIGNING_ALLOWED=NO", "build",
        ])
        app = derived_data / "Build/Products/Debug-iphonesimulator/weg-ios.app"
    with (app / "Info.plist").open("rb") as source:
        bundle_id = plistlib.load(source)["CFBundleIdentifier"]

    with tempfile.TemporaryDirectory(prefix="app-store-capture-") as temporary:
        screenshot_dirs: dict[str, Path] = {}
        for family, profile in profiles.items():
            print(f"Capturing {family} on {profile}", flush=True)
            udid = simctl("create", f"WEG screenshots {family}", profile, runtime["identifier"])
            try:
                destination = Path(temporary) / family
                capture_device(udid, app, bundle_id, destination, args.startup_wait)
                screenshot_dirs[family] = destination
            finally:
                # Deleting our disposable device also shuts it down.
                try:
                    simctl("delete", udid)
                except RuntimeError as error:
                    print(f"Warning: could not delete capture simulator {udid}: {error}", file=sys.stderr)
        return generate_assets(
            screenshot_dirs, args.output_dir, args.locale,
            header_size=args.header_size, search_results_size=args.search_results_size,
        )


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    generate = commands.add_parser("generate", help="Process existing real app screenshots.")
    for family in SIZES:
        generate.add_argument(f"--{family}-screenshots-dir", type=Path)
    capture = commands.add_parser("capture", help="Build and capture disposable iOS simulators.")
    capture.add_argument("--phone-device-type", default="iPhone 17 Pro")
    capture.add_argument("--ipad-device-type", default="iPad Pro 13-inch (M5)")
    capture.add_argument("--duo-device-type", help="Optional installed iPhone Duo device type.")
    capture.add_argument("--runtime", help="iOS runtime name or identifier; defaults to latest.")
    capture.add_argument("--app", type=Path, help="Reuse an existing Debug simulator .app.")
    capture.add_argument("--startup-wait", type=float, default=8, help="Image settling time after catalog load.")
    for command in (generate, capture):
        command.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
        command.add_argument("--locale", default="en-US")
        command.add_argument("--header-size", choices=HEADER_SIZES, default=HEADER_SIZES[0])
        command.add_argument(
            "--search-results-size", choices=SEARCH_RESULTS_SIZES,
            default=SEARCH_RESULTS_SIZES[0],
        )
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        import PIL
    except ImportError:
        print(
            "Error: Pillow is required. Install with "
            "`python3 -m pip install -r scripts/requirements-app-store.txt`.",
            file=sys.stderr,
        )
        return 1
    try:
        if args.command == "capture":
            if not math.isfinite(args.startup_wait) or args.startup_wait < 0:
                raise ValueError("--startup-wait must be finite and nonnegative.")
            generated = capture_and_generate(args)
        else:
            directories = {
                family: directory
                for family in SIZES
                if (directory := getattr(args, f"{family}_screenshots_dir")) is not None
            }
            generated = generate_assets(
                directories, args.output_dir, args.locale,
                header_size=args.header_size, search_results_size=args.search_results_size,
            )
        print(f"Generated {len(generated)} images:")
        for path in generated:
            print(f"  {path}")
    except (OSError, ValueError, RuntimeError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
