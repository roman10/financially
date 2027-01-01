#!/usr/bin/env python3
"""Makes the fonts of the PDF files from the one of the app: python3 tool/pdf_fonts.py, in app.

A PDF file can't choose the weight of a font, or digits that are all as wide as each other. So each weight
is a file of its own here, with those digits in it and without what a PDF file has no use for. Needs
`pip install fonttools`.
"""

from pathlib import Path

from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

FONTS = Path(__file__).parent.parent / "fonts"
WEIGHTS = {"Regular": 400, "SemiBold": 600}
UNUSED = ("GSUB", "GPOS", "GDEF", "STAT", "HVAR", "avar")


def digits_of_one_width(font):
    """The glyphs that the feature `tnum` puts in the place of others."""
    table = font["GSUB"].table
    found = {}
    for record in table.FeatureList.FeatureRecord:
        if record.FeatureTag != "tnum":
            continue
        for index in record.Feature.LookupListIndex:
            for part in table.LookupList.Lookup[index].SubTable:
                found.update(getattr(getattr(part, "ExtSubTable", part), "mapping", {}))
    return found


def main():
    for name, weight in WEIGHTS.items():
        font = instancer.instantiateVariableFont(TTFont(FONTS / "Figtree.ttf"), {"wght": weight})
        digits = digits_of_one_width(font)
        for table in font["cmap"].tables:
            for character, glyph in table.cmap.items():
                table.cmap[character] = digits.get(glyph, glyph)
        for table in UNUSED:
            if table in font:
                del font[table]
        font["head"].modified = font["head"].created
        font.recalcTimestamp = False
        font.save(FONTS / f"Figtree-{name}.ttf")


if __name__ == "__main__":
    main()
