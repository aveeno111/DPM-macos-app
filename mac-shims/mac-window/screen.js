// macOS stand-ins for Electron's Windows-only screen.screenToDip* /
// dipToScreen* functions.
//
// DPM's overlay code works in physical pixels (what Windows reports for the
// game window) and converts to DIPs (CSS-ish points) for Electron windows.
// macOS has no global physical-pixel space, so "physical" here means points x
// S, where S is the scale factor of the display the game is on (2 on Retina).
// One global factor keeps every conversion linear and exactly reversible.
'use strict';

let gameScale = null; // set by probe.js when the game window is found

function scale() {
    if (gameScale) return gameScale;
    try {
        return require('electron').screen.getPrimaryDisplay().scaleFactor || 1;
    } catch {
        return 1;
    }
}

const mul = (v, s) => Math.round(v * s);

module.exports = {
    setGameScale(s) {
        gameScale = s > 0 ? s : null;
    },
    scale,
    dipToScreenPoint(p) {
        const s = scale();
        return { x: mul(p.x, s), y: mul(p.y, s) };
    },
    screenToDipPoint(p) {
        const s = scale();
        return { x: p.x / s, y: p.y / s };
    },
    screenToDipRect(_window, r) {
        const s = scale();
        return {
            x: Math.round(r.x / s),
            y: Math.round(r.y / s),
            width: Math.round(r.width / s),
            height: Math.round(r.height / s),
        };
    },
    dipToScreenRect(_window, r) {
        const s = scale();
        return { x: mul(r.x, s), y: mul(r.y, s), width: mul(r.width, s), height: mul(r.height, s) };
    },
};
