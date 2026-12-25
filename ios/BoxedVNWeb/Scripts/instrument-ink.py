#!/usr/bin/env python3
"""Add the optional timing boundary around 26R2's generated RGBA conversion."""
import re
import sys
from pathlib import Path

FRAME = re.compile(r"(function boxedwinePresentSoftwareFrame\(pixels,width,height\)\{)(.*?)(?=function boxedwineSetWebGLPresentSize\()",
                   re.DOTALL)
START = "var source=pixels>>>2;"
FINISH = "Module.boxedwinePresentSoftwareFrame(width,height,rgba.buffer,presentState)"


def apply(source):
    def update(match):
        head, body = match.groups()
        if "bvnInkConversion" in body or body.count(START) != 1 or body.count(FINISH) != 1:
            raise ValueError("Unrecognized 26R2 software frame glue")
        body = body.replace(START, "var bvnInkConversion=globalThis.BVNInk?.conversionStart();" + START)
        body = body.replace(FINISH, "globalThis.BVNInk?.conversionEnd(bvnInkConversion);" + FINISH)
        return head + body
    result, count = FRAME.subn(update, source)
    if count != 1:
        raise ValueError("Expected one 26R2 software frame function")
    return result


if __name__ == "__main__":
    source, destination = map(Path, sys.argv[1:])
    destination.write_text(apply(source.read_text()))
