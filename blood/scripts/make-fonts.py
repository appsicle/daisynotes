#!/usr/bin/env python3
"""Cut fixed weights from the variable fonts: the renderer draws a file at its default weight.

    ~/.local/pipx/venvs/fonttools/bin/python blood/scripts/make-fonts.py
"""
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parents[2]
SRC, OUT = ROOT / "assets/fonts", ROOT / "blood/assets/fonts"
FAMILIES = {"Literata": "literata", "Inter": "inter", "iAWriterQuattro": "quattro", "JetBrainsMono": "mono"}


def cut(job):
    src, italic, weight, name = job
    font = TTFont(SRC / f"{src}{'-Italic' if italic else ''}-Variable.ttf")
    axes = {}
    for axis in font["fvar"].axes:
        want = weight if axis.axisTag == "wght" else 14 if axis.axisTag == "opsz" else axis.defaultValue
        axes[axis.axisTag] = max(axis.minValue, min(axis.maxValue, want))
    instantiateVariableFont(font, axes, inplace=True)
    out = OUT / f"{name}-{weight}{'i' if italic else ''}.ttf"
    font.save(out)
    return out.name


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    jobs = [(s, i, w, n) for s, n in FAMILIES.items() for i in (False, True) for w in (300, 400, 500, 600, 700)]
    with ProcessPoolExecutor(6) as pool:
        print(len(list(pool.map(cut, jobs))), "fonts")
