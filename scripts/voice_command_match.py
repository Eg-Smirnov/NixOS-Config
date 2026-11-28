"""Reusable fuzzy matcher for the local Russian voice commands."""

from __future__ import annotations

import unicodedata

from phonemizer import phonemize
from rapidfuzz import fuzz

COMMANDS = {
    "tv_on": "включи телевизор",
    "tv_off": "выключи телевизор",
    "sleep": "крепкий сон",
    "confirm": "да",
    "cancel": "нет",
    "time": "который час",
}
THRESHOLD = 72.0


def clean(text: str) -> str:
    text = unicodedata.normalize("NFKC", text).lower()
    return " ".join("".join(ch if ch.isalnum() or ch.isspace() else " " for ch in text).split())


def phonetic(text: str) -> str:
    return phonemize(clean(text), language="ru", backend="espeak", strip=True,
                     preserve_punctuation=False, with_stress=False)


def score(candidate: str, expected: str) -> float:
    spelling = fuzz.WRatio(clean(candidate), clean(expected))
    sound = fuzz.WRatio(phonetic(candidate), phonetic(expected))
    return 0.45 * spelling + 0.55 * sound


def match(text: str) -> tuple[str | None, float, list[tuple[str, float]]]:
    ranked = sorted(((name, score(text, phrase)) for name, phrase in COMMANDS.items()),
                    key=lambda item: item[1], reverse=True)
    name, best = ranked[0]
    return (name if best >= THRESHOLD else None), best, ranked
