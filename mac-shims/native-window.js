// macOS version of DPM's Windows-only `native-window` addon: the window,
// keyboard and mouse state its desktop overlay needs. Coordinates are
// "physical" pixels as defined in mac-window/screen.js.
'use strict';

const probe = require('../mac-window/probe.js');
const macScreen = require('../mac-window/screen.js');

function handleOf(win) {
    try {
        return win.getNativeWindowHandle().readUInt32LE(0);
    } catch {
        return 0;
    }
}

module.exports = {
    available: probe.available(),
    loadError: probe.available() ? null : 'dpm-mac-window helper missing',

    getForegroundWindow() {
        const s = probe.state();
        if (s.game && s.frontPid === s.game.pid) return s.game.id;
        if (s.frontPid === process.pid) {
            // One of DPM's own windows (e.g. the overlay editor): answer with the
            // same handle DPM computes for its windows so it can recognise them.
            const { BrowserWindow } = require('electron');
            const w = BrowserWindow.getFocusedWindow();
            return w ? handleOf(w) : 0;
        }
        return s.frontWindow || 0;
    },

    getClientRect(id) {
        const g = probe.state().game;
        if (!g || g.id !== id) return null;
        return macScreen.dipToScreenRect(null, g);
    },

    isKeyDown(vk) {
        const keys = probe.state().keys;
        return probe.macKeysForVk(vk).some((k) => keys.has(k));
    },

    watchPointer: (on) => probe.watchPointer(on),
    drainPointer: () => probe.drainPointer(),

    // Frame capture (used for OCR features) is not implemented on macOS.
    captureClient: () => null,
    disableTransitions: () => true,
};
