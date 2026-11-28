#!/usr/bin/env python3
"""Offline baseline matcher for the local Russian voice commands."""

from __future__ import annotations

import argparse
import sys

from voice_command_match import COMMANDS, THRESHOLD, match


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("text", nargs="*", help="recognized Russian text")
    args = parser.parse_args()
    text = " ".join(args.text) or sys.stdin.read().strip()
    if not text:
        parser.error("provide text as an argument or stdin")
    command, best, ranked = match(text)
    print(f"input: {text!r}")
    print(f"match: {command or 'REJECT'} score={best:.1f} threshold={THRESHOLD:.1f}")
    print("ranking:")
    for name, value in ranked:
        print(f"  {name:8} {value:5.1f}  {COMMANDS[name]}")
    return 0 if command else 1


if __name__ == "__main__":
    raise SystemExit(main())
