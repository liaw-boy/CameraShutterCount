"""Camera Shutter Count, Linux edition."""
import os

APP_ID = "com.liawboy.camerashuttercount"
REPO = "liaw-boy/CameraShutterCount"


def _read_version() -> str:
    here = os.path.dirname(os.path.abspath(__file__))
    for candidate in (os.path.join(here, "VERSION"),                      # installed package
                      os.path.join(here, "..", "..", "VERSION")):         # repo checkout
        try:
            with open(candidate, encoding="utf-8") as f:
                text = f.read().strip()
            if text:
                return text
        except OSError:
            continue
    return "dev"


__version__ = _read_version()
