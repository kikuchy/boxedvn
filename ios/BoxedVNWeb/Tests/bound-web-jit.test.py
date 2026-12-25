import runpy
import subprocess
from pathlib import Path

script = Path(__file__).resolve().parents[1] / "Scripts" / "bound-web-jit.py"
rule = runpy.run_path(str(script))
original = """
function boxedwine_wasm_instantiate(bytes,size,importFns,importCount){return 42;}
function boxedwine_wasm_instantiate_runtime_batch(bytes,size,importFns,importCount,entryCount,outputSlots){return 1;}
function boxedwine_wasm_jit_compilation_paused(){return false;}
"""
adapted = rule["apply"](original)
subprocess.run(["node", "-"], input=adapted + f"""
const assert = require('node:assert/strict');
assert.equal(boxedwine_wasm_jit_compilation_paused(), false);
assert.equal(boxedwine_wasm_instantiate(0, 1024), 42);
assert.equal(boxedwine_wasm_instantiate_runtime_batch(0, {rule["BUDGET"]} - 1024), 1);
assert.equal(boxedwine_wasm_instantiate_runtime_batch(0, 1), 0);
assert.equal(boxedwine_wasm_jit_compilation_paused(), true);
assert.equal(boxedwine_wasm_instantiate(0, 1), -1);
""", text=True, check=True)
for bad in ("not the engine", original + original, adapted):
    try:
        rule["apply"](bad)
    except ValueError:
        continue
    raise AssertionError("Accepted unsupported or already-modified JavaScript")
print("ST-JIT budget, pause return codes, and compatibility tests passed")
