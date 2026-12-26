// Injected at document start only by the measurement scheme.
// Keep coordinates/frames in this session; report only bounded aggregate timings.
(() => {
    "use strict";
    const now = () => performance.now();
    const postUpWindowMs = 2500;
    const stats = (values, precision = 1) => {
        if (!values.length) return "—";
        const sort = [...values].sort((a, b) => a - b);
        return [0.5, 0.95].map(p => Math.round(sort[Math.ceil(sort.length * p) - 1] * precision) / precision).join("/");
    };
    let active, latest, out, loaded, partial, mount, poll, wrappedModule;
    const polls = [], listings = [];
    const options = {capture: true, passive: true};
    const append = (array, value) => {
        if (array.length < 240 && Number.isFinite(value) && value >= 0) array.push(value);
    };
    function status(text) {
        if (out) out.textContent = text;
    }
    function ready(config, isPartial) {
        if (loaded) return;
        loaded = true;
        mount = Boolean(config.mount);
        partial = isPartial;
        out = document.createElement("output");
        out.id = "bvn-ink-metrics";
        out.setAttribute("aria-label", "描画計測");
        out.style.cssText = "position:fixed;bottom:10px;left:10px;max-width:79%;z-index:10000;pointer-events:none;white-space:pre-wrap;background:#182537;color:white;padding:5px 8px;border-radius:6px;font:12px system-ui";
        document.body.append(out);
        status("描画計測：白いキャンバスに黒い鉛筆で、1〜3秒の線を引いてください。");
    }
    function emit(text, fields) {
        status(text);
        const line = "BVNINK " + JSON.stringify(fields);
        console.info(line);
        window.webkit.messageHandlers.bvn.postMessage({op: "inkMetrics", value: line}).catch(() => {});
    }
    function sliceSummary(slices, lo, hi) {
        const run=[0,0,0], sys=[0,0,0], quota=[0,0,0];
        let n=0, edges=0;
        if (!Number.isFinite(lo) || !Number.isFinite(hi) || hi<=lo) return null;
        for (const slice of slices) {
            const [start,end]=slice;
            if (end<=lo || start>=hi) continue;
            // An outer scheduler slice can mix several processes. Do not
            // ascribe an edge slice by guessing a fractional distribution.
            if (start<lo || end>hi) { edges++; continue; }
            n++;
            for(let i=0;i<3;i++) {
                run[i]+=slice[i+2]; sys[i]+=slice[i+5]; quota[i]+=slice[i+8];
            }
        }
        const ms = xs => xs.map(x=>Math.round(x/100)/10);
        return {windowMs:Math.round((hi-lo)*10)/10,n,edges,
            runMs:ms(run),sysMs:ms(sys),schedulerQuota:quota};
    }
    function runSlice(...slice) {
        const s=active;
        if (!s || slice.length!==11 || !slice.every(x=>Number.isFinite(x)&&x>=0) ||
            slice[1]<=slice[0] || slice[0]<s.start) return;
        if (s.cpuSlices.length<6000) s.cpuSlices.push(slice);
        else s.cpuDropped++;
    }
    function finish(stroke, stop) {
        if (stroke !== active) return;
        clearTimeout(stroke.timeout);
        active = null;
        if (!stroke.moves) return;
        const inkPoints = stroke.points.filter(p => p.first !== undefined && p.dark && stroke.ended && p.lastConfirmed >= stroke.ended);
        const ink = inkPoints.map(p => p.first - p.at);
        const split = inkPoints.filter(p => p.readAt !== undefined && p.readAt <= p.first);
        const witnessed = inkPoints.filter(p => p.x11At !== undefined && p.x11At <= p.first);
        const outputSplit = witnessed.filter(p => p.readAt !== undefined && p.readAt <= p.x11At);
        const pointCPU = stroke.cpuSlices.length ? outputSplit
            .map(p => sliceSummary(stroke.cpuSlices,p.readAt,p.x11At))
            .filter(row => row && row.n) : [];
        const end = now();
        const overlapping = polls.filter(p => p.from <= end && (p.until ?? end) >= stroke.start);
        if (poll && !overlapping.includes(poll)) overlapping.push(poll);
        const durations = overlapping.map(p => (p.until ?? end) - p.from);
        const presentHz = stroke.frameAt && stroke.lastFrame > stroke.frameAt
            ? Math.round((stroke.frames - 1) * 1000 / (stroke.lastFrame - stroke.frameAt)) : 0;
        const lists = listings.filter(p => p.from <= end && (p.until ?? end) >= stroke.start);
        const fields = {
            kind: stroke.type, mode: partial ? "partial" : "full", mount, moves: stroke.moves,
            event: stats(stroke.events), dispatch: stats(stroke.dispatch), draw: stats(ink),
            matched: ink.length, samples: stroke.points.length,
            observation: {stop, targetMs: postUpWindowMs,
                postUpMs: stroke.ended ? Math.round(Math.min(end - stroke.ended, postUpWindowMs)) : null,
                postUpFrames: stroke.postUpFrames, unmatched: stroke.points.length - ink.length,
                x11Matched: stroke.points.filter(p => p.readAt !== undefined).length},
            rgba:stats(stroke.rgba), present: stats(stroke.present),
            x11Queue: stats(stroke.x11Queue), x11Events: stroke.x11Queue.length,
            inputToX11: stats(split.map(p => p.readAt - p.at)),
            x11ToInk: stats(split.map(p => p.first - p.readAt)), split: split.length,
            x11Output: witnessed.length, x11OutputAfterRead: outputSplit.length,
            inputToX11Output: stats(witnessed.map(p => p.x11At - p.at)),
            x11ReadToOutput: stats(outputSplit.map(p => p.x11At - p.readAt)),
            x11OutputToInk: stats(witnessed.map(p => p.first - p.x11At)),
            compose: stats(stroke.compose, 10), composedFrames: stroke.compose.length,
            cpuSlices: stroke.cpuSlices.length ? {
                // Buckets: SAI Wine process, wineserver, other guest.
                stroke: sliceSummary(stroke.cpuSlices,stroke.start,stroke.ended||end),
                // Cover earliest matched X11 read through last paired ink.
                // This is across the matched interval; not sum per-event.
                readToInk: split.length ? sliceSummary(stroke.cpuSlices,
                    Math.min(...split.map(p=>p.readAt)),Math.max(...split.map(p=>p.first))) : null,
                toOutputN:pointCPU.length,
                toOutputSai:stats(pointCPU.map(p=>p.runMs[0]),10),
                toOutputWineServer:stats(pointCPU.map(p=>p.runMs[1]),10),
                toOutputElapsed:stats(pointCPU.map(p=>p.windowMs),10),
                dropped:stroke.cpuDropped,
            } : null,
            callbackHz: presentHz, submittedMiB: Math.round(stroke.pixels * 4 / 1048576 * 10) / 10,
            presents: stroke.writes, lists: lists.length, listMs:stats(lists.map(p => (p.until ?? end) - p.from)), folder: overlapping.map((p, i) => [p.reason, Math.round(durations[i]), p.until === undefined]),
        };
        emit("描画 " + (partial ? "差分" : "全画面") + "・" + stroke.type +
             "｜中央値/95% (ms)\n入力待ち " + fields.event + "｜Wasm呼出 " + fields.dispatch +
             "｜入力→線の画素 " + fields.draw + " (" + ink.length + "/" + stroke.points.length + ")" +
             (!stroke.postUpFrames ? " 離した後の画面なし" : stop==="nextStroke" ? " 次の線で観測終了" : "") + "\n提示JS " +
             fields.present + "\nX11待ち " + fields.x11Queue + "｜入力→X11 " + fields.inputToX11 +
             "｜X11→線 " + fields.x11ToInk + " (" + fields.split + ")｜画面合成 " + fields.compose + "\nCanvas " + fields.submittedMiB + " MiB｜D: " +
             (!mount ? "未接続" : !overlapping.length ? "重なりなし"
                 : overlapping.length + "件・最長" + Math.round(Math.max(...durations)) + "ms") + (lists.length ? "・一覧 " + lists.length + "件" : ""), fields);
    }
    // The finger bridge calls Module's export directly. The equivalent pen
    // export may be a cached binding in vendor glue; if no call is observed,
    // leave it blank instead of presenting a guessed dispatch duration.
    function hookInput() {
        const mod = window.Module;
        if (!mod || wrappedModule === mod) return;
        wrappedModule = mod;
        for (const [name, kind] of [["_boxedwineEmscriptenMouseMove", "touch"], ["_boxedwineEmscriptenPen", "pen"]]) {
            const call = mod[name];
            if (typeof call !== "function") continue;
            const wrap = function(...args) {
                const stroke = active;
                if (!stroke || stroke.ended || stroke.type !== kind) return call.apply(this, args);
                const start = now();
                try { return call.apply(this, args); }
                finally { append(stroke.dispatch, now() - start); }
            };
            mod[name] = wrap;
            if (window[name] === call) window[name] = wrap;
        }
    }
    function begin(event) {
        if (!loaded || !window.Module?.__boxedwineInputHandlersInstalled || !event.isPrimary || event.button !== 0 ||
            !["touch", "pen", "mouse"].includes(event.pointerType) ||
            !["canvas", "boxedwine-webgl-canvas-0"].includes(event.target?.id)) return;
        if (active) {
            if (!active.ended) return;
            finish(active, now() >= active.observeUntil ? "window" : "nextStroke");
        }
        hookInput();
        const surface = document.getElementById("boxedwine-webgl-canvas-0");
        if (!surface) return;
        const stroke = {id:event.pointerId, type:event.pointerType, surface, start:now(), ended:0,
            points:[], events:[], dispatch:[], rgba:[], present:[], x11Queue:[], compose:[], cpuSlices:[], cpuDropped:0, frames:0, postUpFrames:0, pixels:0, writes:0, moves:0, sampleAt:-Infinity};
        active = stroke;
        stroke.timeout = setTimeout(() => {
            if (active !== stroke) return;
            finish(stroke, "noRelease");
        }, 9000);
    }
    function matches(buffer, w, h) {
        return buffer && Number.isSafeInteger(w) && Number.isSafeInteger(h) && w > 0 && h > 0 &&
               buffer.byteLength === w * h * 4;
    }
    function near(frame, x, y, isDark) {
        let count = 0;
        const {pixels, w, h} = frame;
        for (let dy = -2; dy <= 2; ++dy) for (let dx = -2; dx <= 2; ++dx) {
            const xx = x + dx, yy = y + dy;
            if (xx < 0 || xx >= w || yy < 0 || yy >= h) continue;
            const j = (yy * w + xx) * 4;
            if (pixels[j+3] > 200 && (isDark ? Math.max(pixels[j],pixels[j+1],pixels[j+2]) < 155
                : Math.min(pixels[j],pixels[j+1],pixels[j+2]) > 234)) count++;
        }
        return isDark ? count >= 2 : count === 25;
    }
    function move(event) {
        const s = active;
        if (!s || s.ended || s.id !== event.pointerId) return;
        const t = now();
        s.moves++;
        const stamp = event.timeStamp > 1e12 ? event.timeStamp - performance.timeOrigin : event.timeStamp;
        if (stamp > 0) append(s.events, t - stamp);
        if (!latest || s.points.length >= 72 || t - s.sampleAt < 22) return;
        const rect = s.surface.getBoundingClientRect();
        if (!rect.width || !rect.height) return;
        const x = Math.round((event.clientX - rect.left) * latest.w / rect.width),
              y = Math.round((event.clientY - rect.top) * latest.h / rect.height);
        if (!near(latest, x, y, false)) return;
        s.sampleAt = t;
        s.points.push({x,y,w:latest.w,h:latest.h,at:t,dark:false,lastConfirmed:0});
    }
    function end(event) {
        const s = active;
        if (!s || s.ended || s.id !== event.pointerId) return;
        s.ended = now();
        clearTimeout(s.timeout);
        // Give the real brush time to catch up; the mark must remain after release.
        s.observeUntil = s.ended + postUpWindowMs;
        s.timeout = setTimeout(() => finish(s, "window"), postUpWindowMs);
    }
    function capture(w, h, buffer) {
        if (!matches(buffer,w,h)) { latest = null; return; }
        if (!latest || latest.source !== buffer || latest.w !== w || latest.h !== h)
            latest = {source:buffer, pixels:new Uint8Array(buffer), w, h};
        const s = active;
        if (!s) return;
        const t = now();
        if (s.ended && t > s.observeUntil) return;
        if (s.ended) s.postUpFrames++;
        if (!s.frameAt) s.frameAt = t;
        s.lastFrame = t;
        s.frames++;
        for (const p of s.points) {
            p.dark = p.w === w && p.h === h && near(latest,p.x,p.y,true);
            if (!p.dark) { p.first = p.x11At = p.x11Window = undefined; continue; }
            p.first ??= t;
            p.lastConfirmed = t;
        }
    }
    function x11Read(x, y, delay) {
        const s = active;
        if (!s || s.type !== "touch" || !Number.isFinite(delay) || delay < 0 || delay > 9000) return;
        const t = now();
        append(s.x11Queue, delay);
        if (!Number.isFinite(x) || !Number.isFinite(y)) return;
        // X timestamps and DOM/Wasm timestamps are different clocks. Compare
        // elapsed ages only. Require one position/time match; never infer a
        // read for coalesced or ambiguous samples.
        let point;
        for (const candidate of s.points) {
            if (Math.abs(candidate.x-x) > 2 || Math.abs(candidate.y-y) > 2 ||
                Math.abs(candidate.at - (t-delay)) > 8) continue;
            if (point) return;
            point = candidate;
        }
        if (point && point.readAt === undefined && t >= point.at &&
            (point.first === undefined || t <= point.first)) point.readAt = t;
    }
    // Sample colocated black-in-white ink from a mapped 32-bit X11 backing
    // window, before the compositor. There is no screen readback and no copy.
    function wantsX11Pixels() { return !!active?.points.length; }
    function x11Pixels(heap, addr, pitch, id, ox, oy, width, height, byteSize) {
        const s = active;
        if (!s || !heap || pitch < width * 4 || byteSize < pitch * height ||
            addr + byteSize > heap.length) return;
        let t;
        for (const p of s.points) {
            // Once the output appeared in the compositor, no later observation
            // can establish that it was already in X11 before composition.
            if (p.first !== undefined) continue;
            const x = p.x - ox, y = p.y - oy;
            if (x < 2 || y < 2 || x + 2 >= width || y + 2 >= height) continue;
            let dark = 0;
            for (let yy = y - 2; yy <= y + 2 && dark < 2; yy++) {
                let j = addr + yy * pitch + (x - 2) * 4;
                for (let xx = 0; xx < 5 && dark < 2; xx++, j += 4) {
                    // XRGB/BGRX backing's unused high byte need not be opaque.
                    if (Math.max(heap[j], heap[j+1], heap[j+2]) < 155) dark++;
                }
            }
            if (dark >= 2 && p.x11At === undefined) {
                t ??= now();
                p.x11At = t;
                p.x11Window = id;
            } else if (dark < 2 && p.x11Window === id) {
                p.x11At = p.x11Window = undefined;
            }
        }
    }
    function present(work, self, args) {
        // Observation runs outside the timing of the renderer itself.
        try { capture(args[0],args[1],args[2]); } catch (_) { latest = null; }
        const s = active, t = now();
        try { return work.apply(self, args); }
        finally { if (s) append(s.present, now() - t); }
    }
    function folder(work, self, args) {
        if (!mount || poll) return work.apply(self, args);
        const entry = {from:now(), reason:["poll","focus","visible","observer"].includes(args[0]) ? args[0] : "other"};
        poll = entry;
        const finishPoll = () => {
            entry.until = now();
            poll = null;
            polls.push(entry);
            if (polls.length > 12) polls.shift();
        };
        try { return Promise.resolve(work.apply(self,args)).finally(finishPoll); }
        catch (error) { finishPoll(); throw error; }
    }
    function list(send) {
        const listing = {from:now()};
        listings.push(listing);
        if (listings.length > 96) listings.shift();
        return send().finally(() => { listing.until = now(); });
    }
    // Nominal RGBA area handed to Canvas. This is not memory bus traffic,
    // GPU memory, or the cost of composing the desktop inside Boxedwine.
    const canvasAPI = window.CanvasRenderingContext2D?.prototype;
    if (canvasAPI?.putImageData) {
        const put = canvasAPI.putImageData;
        canvasAPI.putImageData = function(image, x, y, ...dirty) {
            const result = put.call(this, image, x, y, ...dirty);
            if (active && this.canvas.id === "boxedwine-webgl-canvas-0") {
                const [w,h] = dirty.length === 4 ? dirty.slice(2) : [image.width,image.height];
                active.pixels += Math.abs(w*h);
                active.writes++;
            }
            return result;
        };
    }
    window.addEventListener("pointerdown",begin,options);
    window.addEventListener("pointermove",move,options);
    for (const type of ["pointerup","pointercancel","lostpointercapture"])
        window.addEventListener(type,end,options);
    window.BVNInk = {ready,present,folder,list,x11Read,wantsX11Pixels,x11Pixels,runSlice,sliceActive:()=>Boolean(active),
        compositeStart: () => active ? now() : -1,
        compositeEnd: start => { if (active && start >= active.start) append(active.compose,now()-start); },
        conversionStart: () => active ? now() : undefined,
        conversionEnd: start => { if (active && start !== undefined) append(active.rgba,now()-start); }
    };
})();
