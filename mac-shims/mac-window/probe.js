// Runs the dpm-mac-window helper and keeps its latest report, so DPM's
// synchronous window/keyboard/mouse queries can be answered instantly.
'use strict';

const fs = require('fs');
const path = require('path');
const readline = require('readline');
const { spawn } = require('child_process');
const macScreen = require('./screen.js');

let child = null;
let restarts = 0;
let warned = false;
let state = { game: null, frontPid: 0, frontWindow: 0, keys: new Set(), perm: null };
let watching = false;
let pointer = [];

function helperPath() {
    const candidates = [
        process.env.DPM_MAC_WINDOW_HELPER,
        process.resourcesPath && path.join(process.resourcesPath, 'dpm-mac-window'),
    ];
    return candidates.find((p) => p && fs.existsSync(p)) || null;
}

function onLine(line) {
    let msg;
    try {
        msg = JSON.parse(line);
    } catch {
        return;
    }
    if ('p' in msg) {
        if (watching) {
            const s = macScreen.scale();
            pointer.push({ down: msg.p === 1, x: Math.round(msg.x * s), y: Math.round(msg.y * s) });
            if (pointer.length > 64) pointer.shift();
        }
        return;
    }
    let game = null;
    if (Array.isArray(msg.g)) {
        const [id, pid, x, y, width, height] = msg.g;
        game = { id, pid, x, y, width, height };
        try {
            const d = require('electron').screen.getDisplayMatching({ x, y, width, height });
            macScreen.setGameScale(d.scaleFactor);
            game.fullscreen =
                x === d.bounds.x && y === d.bounds.y && width === d.bounds.width && height === d.bounds.height;
        } catch {}
    }
    if (msg.perm === false && state.perm !== false) {
        console.warn(
            '[MacWindow] Overlay hotkeys need Input Monitoring: System Settings > Privacy & Security > Input Monitoring > DPM',
        );
    }
    state = { game, frontPid: msg.f || 0, frontWindow: msg.fw || 0, keys: new Set(msg.k || []), perm: msg.perm };
}

function ensure() {
    if (child || restarts > 5) return;
    const bin = helperPath();
    if (!bin) {
        if (!warned) console.warn('[MacWindow] dpm-mac-window helper not found; desktop overlay disabled');
        warned = true;
        return;
    }
    child = spawn(bin, [], { stdio: ['pipe', 'pipe', 'ignore'] });
    readline.createInterface({ input: child.stdout }).on('line', onLine);
    child.on('error', (e) => console.warn('[MacWindow] helper failed to start:', e.message));
    child.on('exit', (code) => {
        child = null;
        state = { ...state, game: null };
        if (code !== 0) restarts++;
    });
    console.log('[MacWindow] window helper started');
}

module.exports = {
    available: () => helperPath() !== null,
    // The helper starts on first use, then keeps running while DPM does.
    state() {
        ensure();
        return state;
    },
    watchPointer(on) {
        ensure();
        watching = Boolean(on);
        pointer = [];
    },
    drainPointer() {
        const out = pointer;
        pointer = [];
        return out;
    },
};

// Windows virtual-key code -> macOS key codes (DPM stores hotkeys as VK codes).
const VK = {
    8: [51], 9: [48], 13: [36, 76], 16: [56, 60], 17: [59, 62], 18: [58, 61], 20: [57], 27: [53],
    32: [49], 33: [116], 34: [121], 35: [119], 36: [115], 37: [123], 38: [126], 39: [124], 40: [125],
    45: [114], 46: [117],
    48: [29], 49: [18], 50: [19], 51: [20], 52: [21], 53: [23], 54: [22], 55: [26], 56: [28], 57: [25],
    65: [0], 66: [11], 67: [8], 68: [2], 69: [14], 70: [3], 71: [5], 72: [4], 73: [34], 74: [38],
    75: [40], 76: [37], 77: [46], 78: [45], 79: [31], 80: [35], 81: [12], 82: [15], 83: [1], 84: [17],
    85: [32], 86: [9], 87: [13], 88: [7], 89: [16], 90: [6],
    91: [55], 92: [54],
    96: [82], 97: [83], 98: [84], 99: [85], 100: [86], 101: [87], 102: [88], 103: [89], 104: [91], 105: [92],
    106: [67], 107: [69], 109: [78], 110: [65], 111: [75],
    112: [122], 113: [120], 114: [99], 115: [118], 116: [96], 117: [97], 118: [98], 119: [100],
    120: [101], 121: [109], 122: [103], 123: [111],
    160: [56], 161: [60], 162: [59], 163: [62], 164: [58], 165: [61],
    186: [41], 187: [24], 188: [43], 189: [27], 190: [47], 191: [44], 192: [50],
    219: [33], 220: [42], 221: [30], 222: [39],
};
module.exports.macKeysForVk = (vk) => VK[vk] || [];
