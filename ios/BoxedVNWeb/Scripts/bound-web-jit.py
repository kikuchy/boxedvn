#!/usr/bin/env python3
"""Bound the prebuilt BoxedWine 26R2 ST-JIT glue used only by this app."""
import re
import sys
from pathlib import Path

BUDGET = 96 * 1024 * 1024


def apply(source):
    # Count generated input bytes over the session. WebKit can retain compiled
    # code after BoxedWine frees a slot, so reusing a slot does not restore budget.
    guard = (
        f"var bvnJitAdmitted=0,bvnJitCapped=false;function bvnJitAdmit(size){{"
        f"if(bvnJitCapped||bvnJitAdmitted+size>{BUDGET}){{"
        'if(!bvnJitCapped)console.info("BVN: Web JIT compilation budget reached");'
        "bvnJitCapped=true;return false}bvnJitAdmitted+=size;return true}"
    )
    if "bvnJitAdmit" in source:
        raise ValueError("Expected the unmodified 26R2 ST-JIT glue")

    def replace_once(text, pattern, replacement):
        result, count = re.subn(pattern, replacement, text)
        if count != 1:
            raise ValueError(f"Unrecognized 26R2 ST-JIT glue: {pattern}")
        return result

    # Follow the engine's existing pause/interpreter path. These two functions
    # deliberately have different paused return values.
    for name, paused in (("boxedwine_wasm_instantiate", "-1"), ("boxedwine_wasm_instantiate_runtime_batch", "0")):
        source = replace_once(
            source, rf"function {name}\(bytes,\s*size,[^{{}}]*\)\s*{{",
            lambda m: (guard if paused == "-1" else "") + m[0] + f"if(!bvnJitAdmit(size))return {paused};",
        )
    return replace_once(
        source, r"function boxedwine_wasm_jit_compilation_paused\(\)\s*{\s*return\s+",
        lambda m: m[0] + "bvnJitCapped||",
    )


if __name__ == "__main__":
    source, destination = map(Path, sys.argv[1:])
    destination.write_text(apply(source.read_text()))
