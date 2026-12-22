"""Export PNG previews from the same Icon Composer document as the app."""
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

RESOURCES = Path(__file__).resolve().parents[1] / "Resources"


def main():
    developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    tool = developer.parent / "Applications/Icon Composer.app/Contents/Executables/ictool"
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / "tile.png"
        subprocess.run([
            tool, RESOURCES / "Miyuvo.icon", "--export-image", "--output-file", path,
            "--platform", "macOS", "--rendition", "Default",
            "--width", "1024", "--height", "1024", "--scale", "1",
        ], check=True)
        with Image.open(path) as tile:
            # Icon Composer exports full bleed. Match the system inset for file previews.
            tile = tile.convert("RGBA")
            for size in (1024, 64, 32, 16):
                margin = round(size * 0.098)
                edge = size - 2 * margin
                image = Image.new("RGBA", (size, size))
                image.alpha_composite(tile.resize(
                    (edge, edge), Image.Resampling.LANCZOS
                ), (margin, margin))
                name = "Icon.png" if size == 1024 else f"Icon-{size}.png"
                image.save(RESOURCES / name, icc_profile=tile.info.get("icc_profile"))


if __name__ == "__main__":
    main()
