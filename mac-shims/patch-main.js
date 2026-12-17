// Patches DPM's bundled main.js so its League install lookup knows the macOS
// layout (/Applications/League of Legends.app/Contents/LoL). The lookup only
// knew Windows paths (C:\ProgramData, drive letters).
// Usage: node patch-main.js <path/to/.vite/build/main.js>
'use strict';
const fs = require('fs');

const file = process.argv[2];
let src = fs.readFileSync(file, 'utf8');

// DPM_STRICT=1 (set by update-dpm-mac.sh): fail instead of skipping, so a new
// DPM version whose code changed never gets installed half-patched.
let skipped = 0;
function replaceOnce(re, fn, label) {
    const matches = src.match(new RegExp(re.source, 'g')) || [];
    if (matches.length !== 1) {
        skipped++;
        console.warn(`  ! skipped "${label}" (found ${matches.length} matches; DPM's code may have changed)`);
        return false;
    }
    src = src.replace(re, fn);
    console.log(`  ✓ ${label}`);
    return true;
}

// `async discoverInstallDir(){return await this.fromProductSettings()||...`
// → try a macOS lookup first. `P` is whatever the bundler named the path module.
replaceOnce(
    /async discoverInstallDir\(\)\{return await this\.fromProductSettings\(\)/,
    () => 'async discoverInstallDir(){return await this.fromMacInstall()||await this.fromProductSettings()',
    'League install lookup: try macOS first',
);

replaceOnce(
    /async fromCandidateDrives\(\)\{const e=([A-Za-z_$][\w$]*)\.join\(/,
    (m, P) =>
        `async fromMacInstall(){if(process.platform!=="darwin")return null;` +
        `const y=await this.readFile("/Users/Shared/Riot Games/Metadata/league_of_legends.live/league_of_legends.live.product_settings.yaml");` +
        `const b=(y&&y.match(/product_install_full_path:\\s*"?([^"\\r\\n]+)"?/)||[])[1];` +
        `for(const d of [b&&${P}.join(b.trim(),"Contents","LoL"),"/Applications/League of Legends.app/Contents/LoL"])` +
        `if(d&&await this.dirExists(d))return d;return null}` +
        m,
    'League install lookup: add macOS paths',
);

// The main window is frameless and the page draws its own Windows-style
// minimize/maximize/close buttons in the top-right. On macOS DPM also asked
// for native traffic lights there ("hiddenInset" + a fixed position), so the
// two sets overlap. Keep DPM's own buttons; drop the native ones.
replaceOnce(
    /titleBarStyle:process\.platform==="darwin"\?"hiddenInset":"default"/,
    () => 'titleBarStyle:"default"',
    'Main window: no native traffic lights over DPM\'s own buttons',
);

// ---- In-game overlay: use DPM's own "desktop overlay" fallback on macOS ----
// DPM draws its overlay inside the game on Windows (DLL injection). When that
// fails it can float transparent windows over the game instead. These patches
// let that fallback run on macOS, fed by mac-window/ (a small Swift helper).

// 1. Load the window/keyboard/mouse module on macOS too (it was Windows-only).
replaceOnce(
    /if\(process\.platform!=="win32"\)return ([\w$]+)=([\w$]+);const t=([\w$]+)\.app\.isPackaged\?([\w$]+)\.join\(__dirname,"native-window"\)/,
    (m) => m.replace('process.platform!=="win32"', 'process.platform!=="win32"&&process.platform!=="darwin"'),
    'Overlay: load the macOS window module',
);

// 2. Don't attempt injection on macOS: go straight to the desktop overlay
//    (no retries, no Windows injection-failure reports to DPM).
replaceOnce(
    /=([\w$]+)\|\|process\.env\.DPM_OVERLAY_DESKTOP==="1"/,
    (m, a) => `=${a}||process.platform==="darwin"||process.env.DPM_OVERLAY_DESKTOP==="1"`,
    'Overlay: use desktop windows on macOS',
);

// 3. "Exclusive fullscreen" is a Windows thing; macOS can float windows over
//    a fullscreen game, so don't refuse there.
replaceOnce(
    /return ([\w$]+)==="fullscreen"\|\|\1===null&&([\w$]+)\.isFullscreen\?/,
    (m, y, o) => `return process.platform!=="darwin"&&(${y}==="fullscreen"||${y}===null&&${o}.isFullscreen)?`,
    'Overlay: allow fullscreen games on macOS',
);

// 4. Overlay panels: also show over a game in its own fullscreen Space.
replaceOnce(
    /([\w$]+)\.setAlwaysOnTop\(!0,"screen-saver"\),\1\.setIgnoreMouseEvents\(!0\),\1\.setOpacity\(0\),\1\.showInactive\(\)/,
    (m, n) =>
        m.replace(
            `${n}.showInactive()`,
            `(process.platform==="darwin"&&${n}.setVisibleOnAllWorkspaces(!0,{visibleOnFullScreen:!0})),${n}.showInactive()`,
        ),
    'Overlay: panels float over fullscreen Spaces',
);

// 4b. League's borderless window on macOS is itself at the "screen-saver"
//     level, so overlay panels and toasts go one level above it.
{
    const re = /\.setAlwaysOnTop\(!0,"screen-saver"\)/g;
    const n = (src.match(re) || []).length;
    src = src.replace(re, '.setAlwaysOnTop(!0,"screen-saver",process.platform==="darwin"?1:0)');
    if (!n) skipped++;
    console.log(`  ${n ? '✓' : '!'} Overlay: panels float above League's window (${n} call sites)`);
}

// 5. Electron's screen.screenToDip*/dipToScreen* exist only on Windows/Linux;
//    route them to mac-window/screen.js on macOS.
{
    const re = /\b([\w$]+)\.screen\.(screenToDipRect|screenToDipPoint|dipToScreenPoint|dipToScreenRect)\b/g;
    const n = (src.match(re) || []).length;
    src = src.replace(re, (m, ee, fn) => `(globalThis.__dpmMacScreen||${ee}.screen).${fn}`);
    src = src.replace(
        /^"use strict";/,
        '"use strict";process.platform==="darwin"&&(globalThis.__dpmMacScreen=require(require("path").join(__dirname,"mac-window","screen.js")));',
    );
    if (!n) skipped++;
    console.log(`  ${n ? '✓' : '!'} Overlay: macOS screen coordinate conversions (${n} call sites)`);
}

// ---- Menu bar icon ----
// DPM's tray icon (Show App / Quit) was only created on Windows. Create it on
// macOS too, with a monochrome template icon (made by make-tray.swift) so it
// matches light and dark menu bars.
{
    const fn = (src.match(
        /function ([\w$]+)\(\)\{let t;[\w$]+\.app\.isPackaged\?process\.platform==="win32"\?t=[\w$]+\.join\(__dirname,"assets\/icons\/png\/256x256\.png"\)/,
    ) || [])[1];
    if (fn) {
        const esc = fn.replace(/\$/g, '\\$');
        replaceOnce(
            new RegExp(`process\\.platform==="win32"&&${esc}\\(\\)`),
            () => `(process.platform==="win32"||process.platform==="darwin")&&${fn}()`,
            'Menu bar: show DPM\'s tray icon on macOS',
        );
    } else {
        skipped++;
        console.warn('  ! skipped "Menu bar icon" (tray function not found)');
    }
    const n = (src.match(/assets\/icons\/mac\/tray\.png/g) || []).length;
    src = src.replace(/assets\/icons\/mac\/tray\.png/g, 'assets/icons/mac/trayTemplate.png');
    if (!n) skipped++;
    console.log(`  ${n ? '✓' : '!'} Menu bar: monochrome template icon (${n} paths)`);
}

// "Check for Updates" checks DPM's Windows update feed, which can't update
// this Mac build, so hide it from the tray menu on macOS.
replaceOnce(
    /\{label:"Check for Updates",click:\(\)=>\{([\w$]+)\?\.checkNow\(\)\}\},\{type:"separator"\},/,
    (m) => `...(process.platform==="darwin"?[]:[${m.slice(0, -1)}]),`,
    'Menu bar: hide "Check for Updates" on macOS',
);

// ---- Closing the main window quits DPM on macOS ----
// On Windows the X hides DPM to the tray (or quits). On macOS it only closed
// the window and left DPM running in the background; make it quit fully,
// the same way "Quit" in the menu bar does.
replaceOnce(
    /if\(process\.platform==="win32"&&!([\w$]+)&&!([\w$]+)&&([\w$]+)\)\{if\(([\w$]+)\.get\("app\.closeToTray"\)!==!1\)return ([\w$]+)\.preventDefault\(\),([\w$]+)\?\.park\(\),!1;\1=!0,([\w$]+)\.app\.quit\(\)\}/,
    (m, quitting, updating, _tray, _settings, _evt, _win, electron) =>
        `if(process.platform==="darwin"&&!${quitting}&&!${updating}){${quitting}=!0,${electron}.app.quit()}` + m,
    'Main window: closing it quits DPM on macOS',
);

// ---- Dock icon while running ----
// DPM sets its Dock icon at startup from assets/icons/mac/icon.icns (if that
// file exists). Electron can't load .icns from inside app.asar, so use a PNG
// of the same full-bleed icon (shipped by build-dpm-mac.sh).
replaceOnce(
    /"\.\.\/\.\.\/assets\/icons\/mac\/icon\.icns"\);([\w$]+)\.existsSync\(([\w$]+)\)&&([\w$]+)\.app\.dock\.setIcon/,
    (m) => m.replace('icon.icns', 'icon.png'),
    'Dock: keep the full-bleed icon while DPM runs',
);

// ---- Updates ----
// DPM's built-in updater installs Windows builds; on macOS it can only fail
// or misbehave. Replace it with a check of the same release feed that shows
// a notification pointing to "Update DPM" (update-dpm-mac.sh).
{
    const fetchName = (src.match(/fetchManifest:([\w$]+)/) || [])[1];
    replaceOnce(
        /function ([\w$]+)\(t\)\{const e=([\w$]+)\(process\.execPath,([\w$]+)\.app\.isPackaged,([\w$]+)\.existsSync\),n=([\w$]+)\(process\.resourcesPath\);/,
        (m, _fn, _kind, ee) =>
            m +
            `if(process.platform==="darwin"){(async()=>{try{` +
            `const y=await ${fetchName}(n.url+"/latest.yml"),v=y&&(y.match(/^version:\\s*['"]?([\\d.]+)/m)||[])[1],c=${ee}.app.getVersion();` +
            `const gt=(a,b)=>{const x=a.split(".").map(Number),z=b.split(".").map(Number);for(let i=0;i<Math.max(x.length,z.length);i++)if((x[i]||0)!==(z[i]||0))return(x[i]||0)>(z[i]||0);return!1};` +
            `if(v&&gt(v,c)){t.logger.info("DPM "+v+" is out (this Mac build is "+c+"); run Update DPM");` +
            `${ee}.Notification.isSupported()&&new ${ee}.Notification({title:"DPM "+v+" is available",body:"Open Update DPM to update your Mac version. Your current version keeps working until then."}).show()}` +
            `else t.logger.info("Mac build is up to date ("+c+")")}catch(e){}})();return}`,
        'Updates: Windows updater off on macOS, notify about new versions instead',
    );
}

if (process.env.DPM_STRICT && skipped > 0) {
    console.error(`  ✗ ${skipped} patch(es) could not be applied; not writing a half-patched app`);
    process.exit(1);
}
fs.writeFileSync(file, src);
