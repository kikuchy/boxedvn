(() => {
    "use strict";
    const chunk = 256 * 1024, limit = 192 * 1024 * 1024;
    const bridge = (op, path = [], data = {}) => window.webkit.messageHandlers.bvn.postMessage({op, path, ...data});
    const state = value => bridge("state", [], {value}).catch(() => {});
    const permission = async () => "granted";
    let mounted = null, viewport = null, surface = 0, running = false, report = "", resizeTimer = 0;
    let listingCount = 0, listingBytes = 0;

    // Begin reading the bundled Wine archive while the WebAssembly runtime
    // initializes. The vendor shell still decides when to install the root.
    const rootName = "pilot-wine11.zip";
    const rootURL = new URL("../data/" + rootName, location.href).href;
    const originalLoadFile = loadFile, originalCreateFile = createFile;
    let prefetchedRoot = fetch(rootURL).then(response => {
        if (response.status !== 200) return null;
        return response.arrayBuffer().then(buffer => new Uint8Array(buffer));
    }).catch(() => null);
    loadFile = (prefix, name, callback) => {
        if (!prefetchedRoot || name !== rootName || new URL(prefix + name, location.href).href !== rootURL)
            return originalLoadFile(prefix, name, callback);
        const pending = prefetchedRoot;
        prefetchedRoot = null;
        return pending.then(bytes => bytes ? callback(bytes) : originalLoadFile(prefix, name, callback))
            .catch(failArchiveSetup);
    };
    createFile = (dir, name, bytes) => {
        if (dir !== "/" || name !== rootName) return originalCreateFile(dir, name, bytes);
        // This Uint8Array owns a fetched ArrayBuffer. MEMFS may take it
        // directly rather than making a second ~110 MiB copy.
        return FS.createDataFile(dir, name, bytes, true, true, true);
    };
    const payload = bytes => {
        let value = "";
        for (let i = 0; i < bytes.length; i += 8192)
            value += String.fromCharCode(...bytes.subarray(i, i + 8192));
        return btoa(value);
    };
    function file(path, name, known) {
        return {
            kind: "file", name,
            async getFile() {
                const meta = known || await bridge("stat", path);
                return {lastModified: meta.lastModified, size: meta.size, async arrayBuffer() {
                    if (!Number.isSafeInteger(meta.size) || meta.size < 0 || meta.size > limit)
                        throw Error("D: のファイルが大きすぎます");
                    const bytes = new Uint8Array(meta.size);
                    for (let offset = 0; offset < bytes.length;) {
                        const requested = Math.min(chunk, bytes.length - offset);
                        const value = atob(await bridge("read", path, {offset, count: requested}));
                        if (value.length !== requested) throw Error("読み込み中にファイルが変わりました");
                        for (let i = 0; i < value.length; i++) bytes[offset + i] = value.charCodeAt(i);
                        offset += value.length;
                    }
                    return bytes.buffer;
                }};
            },
            async createWritable() {
                const id = await bridge("begin", path);
                let offset = 0;
                return {
                    async write(bytes) {
                        try {
                            for (let i = 0; i < bytes.length; i += chunk) {
                                const block = bytes.subarray(i, i + chunk);
                                await bridge("chunk", path, {id, offset, bytes: payload(block)});
                                offset += block.length;
                            }
                        } catch (e) {
                            await bridge("abort", path, {id}).catch(() => {});
                            throw e;
                        }
                    },
                    async close() { await bridge("finish", path, {id, size: offset}); }
                };
            }
        };
    }
    function directory(path, name) {
        return {
            kind: "directory", name, queryPermission: permission, requestPermission: permission,
            async *values() {
                if (path.length === 0) { listingCount = 0; listingBytes = 0; }
                const items = await bridge("list", path);
                for (const meta of items) {
                    if (!BVNFilename.nameOK(meta.name)) continue;
                    const child = [...path, meta.name];
                    const name = BVNFilename.encode(meta.name);
                    listingCount++;
                    if (meta.kind === "file") listingBytes += meta.size;
                    if (listingCount > 500 || listingBytes > 256 * 1024 * 1024)
                        throw Error("D: の試験上限を超えました（500項目・合計256 MB）。小さい作業フォルダを選んでください。");
                    yield meta.kind === "directory" ? directory(child, name) : file(child, name, meta);
                }
            },
            async getFileHandle(name) { return file([...path, BVNFilename.decode(name)], name); },
            async getDirectoryHandle(name, options) {
                const child = [...path, BVNFilename.decode(name)];
                if (options?.create) await bridge("mkdir", child);
                return directory(child, name);
            },
            async removeEntry(name) { await bridge("remove", [...path, BVNFilename.decode(name)]); }
        };
    }

    const hello = bridge("hello").then(config => {
        mounted = config.mount ? directory([], config.mount) : null;
        window.BVNViewport(config.width, config.height);
    });
    const lightweightDisplay = new URLSearchParams(location.search).get("lightweightDisplay") === "1";
    function logicalViewport(width, height) {
        // Reduce both axes equally without making the Windows desktop smaller
        // than its supported minimum. CSS still fills the native iPad view.
        const scale = lightweightDisplay ? Math.min(1, Math.max(5 / 6, 640 / width, 480 / height)) : 1;
        return {width: Math.max(640, Math.round(width * scale)), height: Math.max(480, Math.round(height * scale))};
    }
    window.BVNViewport = (width, height) => {
        if (width <= 0 || height <= 0) return;
        viewport = logicalViewport(width, height);
        if (surface) fitSurface();
        clearTimeout(resizeTimer);
        resizeTimer = setTimeout(writeViewport, 120);
    };

    function fitSurface() {
        if (!viewport || !surface) return;
        const style = document.documentElement.style;
        style.setProperty("--bvn-surface-width", (100 * surface / Math.min(viewport.width, surface)) + "%");
        style.setProperty("--bvn-surface-height", (100 * surface / Math.min(viewport.height, surface)) + "%");
    }

    function writeViewport() {
        if (!running || !viewport) return;
        try {
            FS.mkdirTree(ROOT + "/tmp");
            FS.writeFile(ROOT + "/tmp/bvn-viewport.txt", `${Math.min(viewport.width, surface)} ${Math.min(viewport.height, surface)}\n`);
        } catch (_) {}
    }

    const showHostFailure = logHostFolderMessage;
    logHostFolderMessage = (message, isError) => {
        showHostFailure(message, isError);
        if (isError) state(message?.includes("conflicting path")
            ? "D: に反映できない変更があります。作品を閉じず、D:メニューから反映を確認してください。"
            : "D: " + message);
        // FSFS logs "Synced" even if this same automatic sync skipped files.
    };
    isHostFolderAccessSupported = () => true;
    getAutoRun = () => true; // The folder grant already came from the native picker.
    isHostFolderHandlePersistenceSupported = () => false; // Swift stores the real bookmark.
    getHostFolderHandleForMount = async () => { await hello; return mounted; };

    window.BVNFlush = async () => {
        try {
            await hello;
            const mount = running && Config.hostFolderEnabled && getHostFolderMount();
            if (!mounted || !mount || typeof mount.type?.syncfs !== "function")
                throw Error("D: の準備ができていません。");
            // Unlike the browser shell's wrapper, keep the reconciliation result.
            const result = await new Promise((resolve, reject) =>
                mount.type.syncfs(mount, false, (err, result) => err ? reject(err) : resolve(result)));
            if (!Array.isArray(result?.conflicts))
                throw Error("書き込み結果を取得できませんでした。");
            if (result.conflicts.length) {
                const path = result.conflicts[0].path.slice(mount.mountpoint.length + 1).split("/").map(BVNFilename.decode).join("/");
                throw Error(`${path} など ${result.conflicts.length} 件に未反映の変更があります。`);
            }
            if (mount.fsfsPersistState)
                throw Error("書き込み処理中です。少し待ってからもう一度お試しください。");
            return {ok: true};
        } catch (error) {
            return {ok: false, error: String(error.message || error)};
        }
    };
    const originalStart = startEmulator;
    startEmulator = () => {
        const initial = viewport || logicalViewport(window.innerWidth, window.innerHeight);
        surface = Math.max(768, initial.width, initial.height);
        Config.resolution = surface + "x" + surface;
        fitSurface();
        running = true;
        writeViewport();
        originalStart();
        if (!mounted || Config.hostFolderEnabled) state("running");
        setInterval(() => {
            try {
                if (FS.analyzePath(ROOT + "/tmp/bvn-viewport-result.txt").exists) {
                    const value = FS.readFile(ROOT + "/tmp/bvn-viewport-result.txt", {encoding: "utf8"}).trim();
                    if (value.startsWith("BVNVIEW") && value !== report) {
                        report = value; console.info(value);
                        bridge("diagnostic", [], {value}).catch(() => {});
                        if (/launch failed|BVNDRIVE/.test(value)) state(value);
                    }
                }
            } catch (_) {}
        }, 800);
    };
    window.addEventListener("error", e => state("BoxedWine: " + (e.message || "読み込みエラー")));
    window.addEventListener("unhandledrejection", e => state("BoxedWine: " + String(e.reason)));
})();
