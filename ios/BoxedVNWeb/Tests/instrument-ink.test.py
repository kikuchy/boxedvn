import runpy
import subprocess
from pathlib import Path

rule = runpy.run_path(str(Path(__file__).resolve().parents[1] / "Scripts" / "instrument-ink.py"))
initial = """
var Module = { boxedwinePresentSoftwareFrame() { calls.push("present"); } };
var calls = [], presentState;
function boxedwinePresentSoftwareFrame(pixels,width,height){
    var source=pixels>>>2;
    var rgba={buffer:source};
    calls.push("convert");
    Module.boxedwinePresentSoftwareFrame(width,height,rgba.buffer,presentState);
}
function boxedwineSetWebGLPresentSize(width,height){}
"""
adapted = rule["apply"](initial)
subprocess.run(["node","-"],text=True,check=True,input=adapted+"""
const assert=require("node:assert/strict");
boxedwinePresentSoftwareFrame(0,4,4);
assert.deepEqual(calls.splice(0),["convert","present"]);
globalThis.BVNInk={conversionStart(){calls.push("begin");return 5;},
    conversionEnd(start){assert.equal(start,5);calls.push("end");}};
boxedwinePresentSoftwareFrame(0,4,4);
assert.deepEqual(calls,["begin","convert","end","present"]);
""")
for invalid in ("missing", adapted, initial+initial):
    try:
        rule["apply"](invalid)
    except ValueError:
        continue
    raise AssertionError("Accepted invalid or already instrumented input")
print("ST-JIT color conversion probe passed")
