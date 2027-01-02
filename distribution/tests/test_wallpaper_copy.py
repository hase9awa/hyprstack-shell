"""Run with python3 distribution/tests/test_wallpaper_copy.py /path/to/cmake-build."""
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile


def main():
    source = Path(__file__).resolve().parents[2] / "shell/plugin/src/Hyprstack"
    build = Path(sys.argv[1]).resolve() / "shell/plugin/src/Hyprstack"
    flags = shlex.split(subprocess.check_output(
        ["pkg-config", "--cflags", "--libs", "Qt6Gui", "Qt6Qml", "Qt6Concurrent"], text=True))
    with tempfile.TemporaryDirectory(prefix="hyprstack-wallpaper-") as directory:
        executable = Path(directory) / "wallpaper-copy"
        subprocess.run(["c++", "-std=c++23", "-I" + str(source),
                        str(Path(__file__).with_name("wallpaper_copy.cpp")),
                        str(build / "Models/libhyprstack-models.so"),
                        str(build / "Images/libhyprstack-images.so"),
                        "-Wl,-rpath," + str(build / "Models") + ":" + str(build / "Images"),
                        *flags, "-o", str(executable)], check=True)
        subprocess.run([executable], check=True, timeout=30)


if __name__ == "__main__":
    main()
