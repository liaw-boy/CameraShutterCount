"""Experimental USB reading through libgphoto2 (python-gphoto2).

Read-only by construction: this module only calls detection, init, get_config and get_value.
It never sets configuration, captures, uploads or deletes (a test enforces that). It only works
when libgphoto2 exposes a shutter-counter entry for the connected camera model."""
from __future__ import annotations

from typing import List, Optional, Tuple

from .database import lookup
from .models import Method, Report, clean_text, detect_brand

COUNTER_NAMES = ("shuttercounter", "shuttercount")
SERIAL_NAMES = ("serialnumber", "eosserialnumber")

try:                                    # optional dependency
    import gphoto2 as gp                # type: ignore
except Exception:                       # ImportError or a broken native library
    gp = None


def available() -> bool:
    return gp is not None


def detect_cameras() -> Optional[List[str]]:
    """Names of connected cameras, empty when none or when gphoto2 is unavailable, None when the check failed."""
    if gp is None:
        return []
    try:
        return [name for name, _port in gp.Camera.autodetect()]
    except Exception:
        return None


def next_camera(current: Optional[str], cameras: Optional[List[str]]) -> Optional[str]:
    """The camera to show after a check. A failed check says nothing: treating it as an unplug would make the
    next good one read the camera again without being asked."""
    if cameras is None or current in cameras:
        return current
    return cameras[0] if cameras else None


def _find(config, names: Tuple[str, ...]) -> Optional[str]:
    """Depth-first search of the config tree for a leaf with one of the given names."""
    stack = [config]
    while stack:
        node = stack.pop()
        try:
            if node.get_name() in names and node.get_type() != gp.GP_WIDGET_SECTION:
                return str(node.get_value())
            for i in range(node.count_children()):
                stack.append(node.get_child(i))
        except Exception:
            continue
    return None


def read_counter(camera_name: Optional[str] = None) -> Optional[Report]:
    if gp is None:
        return None
    camera = gp.Camera()
    try:
        camera.init()
        config = camera.get_config()
        raw = _find(config, COUNTER_NAMES)
        if raw is None:
            return None
        try:
            count = int(raw.strip())
        except ValueError:
            return None
        if not 0 <= count <= 0xFFFFFFFF:
            return None
        name = clean_text(camera.get_abilities().model or camera_name or "Camera")   # the one opened, not the one expected
        serial = clean_text(_find(config, SERIAL_NAMES) or "N/A")
        info = lookup(name)
        return Report(camera_name=name, brand=detect_brand(name), serial=serial, shutter_count=count,
                      rated_life=info.rated_life, method=Method.USB)
    except Exception:
        return None
    finally:
        try:
            camera.exit()
        except Exception:
            pass
