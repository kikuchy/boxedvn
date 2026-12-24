// Match Boxedwine 26R2 Fs::localNameToRemote, without exposing escaped names in Files.
(function (global) {
    "use strict";
    const toToken = {":":"(_colon_)", "?":"(_question_)", "@":"(_at_)", ".":"(_dot_)", " ":"(_space_)"};
    const tokens = /\(_(?:colon|question|at|dot|space|x[0-9a-fA-F]{2})_\)/g;
    const fromToken = Object.fromEntries(Object.entries(toToken).map(([character, token]) => [token, character.charCodeAt(0)]));
    const nameOK = name => name.length && name !== "." && name !== ".." && !/[\/\\\0]/.test(name)
        && !/\.link$/i.test(name) && !name.match(tokens);
    const encode = name => {
        if (!nameOK(name)) throw Error("Unsupported D: filename");
        const bytes = new TextEncoder().encode(name);
        return Array.from(bytes, (byte, index) => {
            const ch = String.fromCharCode(byte);
            if (byte >= 128) return "(_x" + byte.toString(16).toUpperCase().padStart(2, "0") + "_)";
            if (ch === ":" || ch === "?" || ch === "@" || (index === bytes.length - 1 && (ch === "." || ch === " "))) return toToken[ch];
            return ch;
        }).join("");
    };
    const decode = path => {
        const bytes = [];
        let last = 0;
        for (const match of path.matchAll(tokens)) {
            bytes.push(...new TextEncoder().encode(path.slice(last, match.index)));
            bytes.push(fromToken[match[0]] ?? parseInt(match[0].slice(3, 5), 16));
            last = match.index + match[0].length;
        }
        bytes.push(...new TextEncoder().encode(path.slice(last)));
        const name = new TextDecoder("utf-8", {fatal: true}).decode(Uint8Array.from(bytes));
        if (encode(name) !== path) throw Error("Invalid D: filename");
        return name;
    };
    const api = {encode, decode, nameOK};
    if (typeof module !== "undefined") module.exports = api;
    else global.BVNFilename = api;
})(globalThis);
