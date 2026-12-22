from io import BytesIO
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageCms

from app_store_assets import CREATIVE_SAFE_AREAS, draw_creative_asset, generate_assets, main


class AppStoreAssetsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.output = self.root / "output"

    def source(self, family, name, size, mode="RGB"):
        directory = self.root / family
        directory.mkdir(exist_ok=True)
        path = directory / name
        Image.new(mode, size, "red").save(path)
        return directory

    def test_every_requested_size_is_preserved_as_opaque_png(self):
        expected = {
            "phone": [(2556, 1179), (1179, 2556), (2622, 1206), (1206, 2622)],
            "duo": [(2034, 1398), (1398, 2034), (2853, 2007), (2007, 2853)],
            "ipad": [(2732, 2048), (2048, 2732), (2752, 2064), (2064, 2752)],
        }
        directories = {}
        for family, sizes in expected.items():
            for index, size in enumerate(sizes, start=1):
                directories[family] = self.source(family, f"{index:02d}.png", size, "RGBA")
        generated = generate_assets(directories, self.output, "en-US")
        self.assertEqual(len(generated), 14)
        for family, sizes in expected.items():
            for index, size in enumerate(sizes, start=1):
                with self.subTest(family=family, size=size):
                    with Image.open(self.output / "en-US" / family / f"{index:02d}.png") as image:
                        self.assertEqual(image.size, size)
                        self.assertEqual(image.mode, "RGB")
                        self.assertEqual(image.format, "PNG")

    def test_scaled_source_preserves_content_and_flattens_alpha(self):
        directory = self.source("phone", "01.png", (393, 852), "RGBA")
        with Image.open(directory / "01.png") as original:
            image = original.copy()
        image.putpixel((0, 0), (0, 0, 0, 0))
        image.save(directory / "01.png")
        generated = generate_assets({"phone": directory}, self.output, "en-US")
        with Image.open(generated[0]) as result:
            self.assertEqual(result.size, (1179, 2556))
            self.assertEqual(result.getpixel((0, 0)), (255, 255, 255))
            self.assertEqual(result.getpixel((1178, 2555)), (255, 0, 0))

    def test_exif_orientation_is_applied_before_dimensions_are_checked(self):
        directory = self.root / "phone"
        directory.mkdir()
        image = Image.new("RGB", (852, 393), "red")
        exif = Image.Exif()
        exif[274] = 6
        image.save(directory / "01.jpg", exif=exif)
        generated = generate_assets({"phone": directory}, self.output, "en-US")
        with Image.open(generated[0]) as result:
            self.assertEqual(result.size, (1179, 2556))
            self.assertNotIn(274, result.getexif())

    def test_wrong_aspect_ratio_fails_without_modifying_existing_output(self):
        phone = self.source("phone", "01.png", (393, 852))
        existing = generate_assets({"phone": phone}, self.output, "en-US")[0]
        before = existing.read_bytes()
        duo = self.source("duo", "01.png", (393, 852))
        with self.assertRaisesRegex(ValueError, "duo.*unsupported aspect"):
            generate_assets({"phone": phone, "duo": duo}, self.output, "en-US")
        self.assertEqual(existing.read_bytes(), before)
        self.assertFalse((self.output / "en-US" / "duo").exists())

    def test_regeneration_removes_only_stale_numbered_files_for_selected_family(self):
        phone = self.source("phone", "01.png", (393, 852))
        self.source("phone", "02.png", (393, 852))
        ipad = self.source("ipad", "01.png", (688, 917))
        generated = generate_assets({"phone": phone, "ipad": ipad}, self.output, "en-US")
        ipad_output = self.output / "en-US" / "ipad" / "01.png"
        note = generated[0].parent / "notes.txt"
        note.write_text("keep")
        (phone / "02.png").unlink()
        generate_assets({"phone": phone}, self.output, "en-US")
        self.assertFalse((generated[0].parent / "02.png").exists())
        self.assertTrue(ipad_output.exists())
        self.assertEqual(note.read_text(), "keep")

    def test_invalid_cli_inputs_fail_explicitly(self):
        self.assertEqual(main(["generate"]), 1)
        phone = self.root / "phone"
        phone.mkdir()
        with self.assertRaisesRegex(ValueError, "1 to 10"):
            generate_assets({"phone": phone}, self.output, "en-US")
        for index in range(11):
            self.source("phone", f"{index:02d}.png", (10, 20))
        with self.assertRaisesRegex(ValueError, "1 to 10"):
            generate_assets({"phone": phone}, self.output, "en-US")
        with self.assertRaisesRegex(ValueError, "Locale"):
            generate_assets({"phone": phone}, self.output, "../elsewhere")
        self.assertEqual(main(["capture", "--startup-wait", "nan"]), 1)

    def test_creative_sizes_preserve_full_screens_within_apple_safe_areas(self):
        directory = self.source("phone", "01.png", (393, 852))
        source = directory / "01.png"
        image = Image.new("RGB", (393, 852), "red")
        # Mark opposite edges to detect cropping or loss of the complete screen.
        for y in range(10):
            for x in range(393):
                image.putpixel((x, y), (0, 255, 0))
                image.putpixel((x, 851 - y), (0, 0, 255))
        image.save(source)
        for size in ((3840, 1646), (5244, 2950), (3840, 2560), (1920, 1280)):
            with self.subTest(size=size):
                path = self.root / "creative.png"
                draw_creative_asset([source, source], path, size)
                with Image.open(path) as result:
                    self.assertEqual(result.size, size)
                    self.assertEqual(result.mode, "RGB")
                    self.assertEqual(result.format, "PNG")
                    profile = ImageCms.ImageCmsProfile(BytesIO(result.info["icc_profile"]))
                    self.assertIn("sRGB", ImageCms.getProfileDescription(profile))
                    x, y, width, height = CREATIVE_SAFE_AREAS[size]
                    for channel in (0, 1, 2):
                        mask = result.getchannel(channel).point(
                            lambda value: 255 if value > 240 else 0
                        )
                        bounds = mask.getbbox()
                        self.assertIsNotNone(bounds)
                        self.assertGreaterEqual(bounds[0], x)
                        self.assertGreaterEqual(bounds[1], y)
                        self.assertLessEqual(bounds[2], x + width)
                        self.assertLessEqual(bounds[3], y + height)

    def test_cli_generates_selected_creative_sizes(self):
        directory = self.source("phone", "01.png", (393, 852))
        self.assertEqual(main([
            "generate", "--phone-screenshots-dir", str(directory),
            "--output-dir", str(self.output), "--header-size", "5244x2950",
            "--search-results-size", "3840x2560",
        ]), 0)
        for name, size in (("header.png", (5244, 2950)), ("search-results.png", (3840, 2560))):
            with Image.open(self.output / "en-US" / name) as result:
                self.assertEqual(result.size, size)
        with self.assertRaisesRegex(ValueError, "Unsupported"):
            generate_assets({"phone": directory}, self.output, "en-US", header_size="10x10")


if __name__ == "__main__":
    unittest.main()
