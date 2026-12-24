"""Source dumps kept across runs, for development: see _db.keep_dumps().

A working file's presence means "work to do" to the step that reads it, so a
kept copy lives aside, under `<dir>/kept/<file name>/<version>`, and comes
back only once a step has decided to fetch that exact version. Both ways are
hard links: nothing is copied, and the pipeline unlinks its working file as
usual.
"""

import logging
import os
import shutil
from pathlib import Path

from src.pipeline._db import keep_dumps

logger = logging.getLogger(__name__)


def _dir(path: Path) -> Path:
    return path.parent / "kept" / path.name


def keep(path: Path, version: str) -> None:
    """Keep `path` as `version`, dropping the other versions of that file."""
    if not keep_dumps():
        return
    kept_dir = _dir(path)
    if kept_dir.exists():
        shutil.rmtree(kept_dir)
    kept_dir.mkdir(parents=True)
    os.link(path, kept_dir / version)
    logger.info("Kept %s as version %s", path.name, version)


def restore(path: Path, version: str) -> bool:
    """Put the kept `version` of `path` back in place; False if not kept."""
    if not keep_dumps():
        return False
    kept = _dir(path) / version
    if not kept.exists():
        return False
    os.link(kept, path)
    logger.info("Restored %s version %s, skipping the download", path.name, version)
    return True
