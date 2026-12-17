// macOS stand-in for DPM's Windows-only `electron-overlay` native addon.
//
// The real addon injects a DLL into the League game process to draw the
// in-game overlay; none of that exists on macOS. Every call here is a safe
// no-op, except getLCUCredentials(), which reads the League client's
// credentials the macOS way (lockfile, then the LeagueClientUx command line).
'use strict';

const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const PRODUCT_SETTINGS =
    '/Users/Shared/Riot Games/Metadata/league_of_legends.live/league_of_legends.live.product_settings.yaml';

function leagueDirs() {
    const dirs = [];
    try {
        const yaml = fs.readFileSync(PRODUCT_SETTINGS, 'utf8');
        const m = yaml.match(/product_install_full_path:\s*"?([^"\r\n]+)"?/);
        if (m) dirs.push(path.join(m[1].trim(), 'Contents', 'LoL'));
    } catch {}
    dirs.push('/Applications/League of Legends.app/Contents/LoL');
    return [...new Set(dirs)];
}

function isAlive(pid) {
    try {
        process.kill(pid, 0);
        return true;
    } catch (e) {
        return e.code === 'EPERM';
    }
}

function fromLockfile() {
    for (const dir of leagueDirs()) {
        try {
            const parts = fs.readFileSync(path.join(dir, 'lockfile'), 'utf8').trim().split(':');
            if (parts.length < 5) continue;
            const processId = Number(parts[1]);
            const port = Number(parts[2]);
            const password = parts[3];
            if (!port || !password) continue;
            if (Number.isFinite(processId) && !isAlive(processId)) continue;
            return { processId, port, password };
        } catch {}
    }
    return null;
}

function fromProcessList() {
    try {
        const out = execFileSync('/bin/ps', ['-A', '-o', 'pid=,args='], {
            encoding: 'utf8',
            timeout: 3000,
            maxBuffer: 16 * 1024 * 1024,
        });
        for (const line of out.split('\n')) {
            if (!line.includes('LeagueClientUx')) continue;
            const port = line.match(/--app-port=(\d+)/);
            const token = line.match(/--remoting-auth-token=([\w-]+)/);
            if (port && token) {
                return {
                    processId: parseInt(line.trim(), 10),
                    port: Number(port[1]),
                    password: token[1],
                };
            }
        }
    } catch {}
    return null;
}

// The League game window, described the way DPM expects from Windows. DPM
// finds the game by this exact title; injecting into it is impossible on
// macOS, so DPM then switches to its desktop overlay (floating windows).
function getTopWindows() {
    let probe, macScreen;
    try {
        probe = require('../mac-window/probe.js');
        macScreen = require('../mac-window/screen.js');
    } catch {
        return [];
    }
    const g = probe.state().game;
    if (!g) return [];
    const bounds = macScreen.dipToScreenRect(null, g);
    return [
        {
            windowId: g.id,
            processId: g.pid,
            title: 'League of Legends (TM) Client',
            bounds,
            virtualBounds: bounds,
            isFullscreen: Boolean(g.fullscreen),
            dpi: Math.round(96 * macScreen.scale()),
            dpiAwareness: 2,
        },
    ];
}

const api = {
    getTopWindows,
    injectProcess: async () => ({
        injectHelper: '',
        injectDll: '',
        injectSucceed: false,
        helperExitCode: -1,
        helperOutput: 'in-game overlay is not supported on macOS',
    }),
    getLCUCredentials: () => fromLockfile() || fromProcessList(),
    start: () => {},
    stop: () => {},
    setEventCallback: () => {},
    setHotkeys: () => {},
    sendCommand: () => {},
    addWindow: () => ({ bufferCreated: false }),
    closeWindow: () => {},
    sendWindowBounds: () => ({ bufferRecreated: false, bufferCreateFailed: false }),
    sendFrameBuffer: () => null,
    sendFrameBufferRegion: () => null,
    translateInputEvent: () => null,
};

// Anything the app calls that isn't listed above becomes a harmless no-op.
module.exports = new Proxy(api, {
    get(target, prop) {
        if (prop in target) return target[prop];
        if (typeof prop !== 'string' || prop === 'then' || prop === '__esModule') return undefined;
        return () => undefined;
    },
});
