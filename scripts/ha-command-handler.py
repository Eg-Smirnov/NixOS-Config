#!/usr/bin/env python3
"""Select a local HA command, or explicitly fall back to Assist.

The output is a small JSON envelope suitable for a Home Assistant command
adapter. This handler never executes a command and never replaces Assist when
confidence is below the shared matcher threshold.
"""

from __future__ import annotations

import argparse
import json
import sys

from voice_command_match import THRESHOLD, match


def handle(text: str) -> dict[str, object]:
    command, confidence, ranked = match(text)
    if command is None:
        return {
            "handled": False,
            "delegate": "assist",
            "confidence": round(confidence, 2),
            "threshold": THRESHOLD,
        }
    return {
        "handled": True,
        "command": command,
        "confidence": round(confidence, 2),
        "threshold": THRESHOLD,
        "alternatives": [name for name, _ in ranked[1:]],
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("text", nargs="*", help="recognized Russian text")
    args = parser.parse_args()
    text = " ".join(args.text) or sys.stdin.read().strip()
    if not text:
        parser.error("provide text as an argument or stdin")
    print(json.dumps(handle(text), ensure_ascii=False, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
