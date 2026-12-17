// dpm-mac-window: tiny helper that tells DPM's desktop overlay where the
// League game window is and what the mouse and keyboard are doing.
//
// Writes one JSON line to stdout whenever something changes:
//   {"g":[windowId,pid,x,y,w,h] | null, "f":frontmostPid, "fw":frontWindowId,
//    "k":[pressed mac key codes], "perm":inputMonitoringGranted}
// and one line per mouse-button change:
//   {"p":1|0, "x":..., "y":...}        (points, top-left origin)
// Exits when stdin closes (DPM quit).
import Cocoa
import CoreGraphics

setvbuf(stdout, nil, _IOLBF, 0)

// DPM_MAC_GAME_BUNDLE lets you point it at another app's window, for testing.
let gameBundleId = ProcessInfo.processInfo.environment["DPM_MAC_GAME_BUNDLE"]
    ?? "com.riotgames.LeagueofLegends.GameClient"
var isGame: [pid_t: Bool] = [:]
var lastState = ""
var lastButton = false
var tick = 0
var game: [Int] = []
var front: (pid: Int, win: Int) = (0, 0)

func emit(_ obj: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: obj),
       let line = String(data: data, encoding: .utf8) {
        print(line)
    }
}

func pidIsGame(_ pid: pid_t) -> Bool {
    if let known = isGame[pid] { return known }
    let yes = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == gameBundleId
    isGame[pid] = yes
    return yes
}

// Window list is front-to-back, in points with a top-left origin: the same
// coordinate space Electron's screen API uses on macOS. League's borderless
// window sits at a raised level (1000), so any layer counts; the game's
// largest window is the one that matters (it also owns small 30pt strips).
func scanWindows() {
    game = []
    let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
    front = (Int(frontPid), 0)
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                               kCGNullWindowID) as? [[String: Any]] else { return }
    var gameArea: CGFloat = 0
    for w in list {
        guard let pid = w[kCGWindowOwnerPID as String] as? pid_t,
              let id = w[kCGWindowNumber as String] as? Int,
              let bd = w[kCGWindowBounds as String] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: bd),
              r.width >= 50, r.height >= 50 else { continue }
        if pid == frontPid && front.win == 0 { front.win = id }
        if pidIsGame(pid) && r.width * r.height > gameArea {
            gameArea = r.width * r.height
            game = [id, Int(pid), Int(r.minX), Int(r.minY), Int(r.width), Int(r.height)]
        }
    }
}

func mouseTopLeft() -> (Double, Double) {
    let loc = NSEvent.mouseLocation
    let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
    return (Double(loc.x), Double(primaryHeight - loc.y))
}

// DPM_NO_PERMISSION_PROMPT=1 skips the one-time macOS permission prompt (for testing).
var permAsked = ProcessInfo.processInfo.environment["DPM_NO_PERMISSION_PROMPT"] != nil
func step() {
    if getppid() == 1 { exit(0) }

    // Window positions: 4x a second is plenty (DPM itself re-reads every 250 ms).
    if tick % 5 == 0 { scanWindows() }
    tick += 1

    // Keyboard: needs Input Monitoring permission for keys pressed in other apps.
    var perm = true
    if #available(macOS 10.15, *) {
        perm = CGPreflightListenEventAccess()
        if !perm && !permAsked { permAsked = true; _ = CGRequestListenEventAccess() }
    }
    var keys: [Int] = []
    for code in 0..<128 where CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code)) {
        keys.append(code)
    }

    let button = (NSEvent.pressedMouseButtons & 1) != 0
    if button != lastButton {
        lastButton = button
        let (x, y) = mouseTopLeft()
        emit(["p": button ? 1 : 0, "x": x, "y": y])
    }

    let state: [String: Any] = [
        "g": game.isEmpty ? NSNull() : game,
        "f": front.pid, "fw": front.win,
        "k": keys, "perm": perm,
    ]
    if let data = try? JSONSerialization.data(withJSONObject: state, options: [.sortedKeys]),
       let line = String(data: data, encoding: .utf8), line != lastState {
        lastState = line
        print(line)
    }
}

FileHandle.standardInput.readabilityHandler = { h in
    if h.availableData.isEmpty { exit(0) }
}

let timer = Timer(timeInterval: 0.05, repeats: true) { _ in step() }
RunLoop.main.add(timer, forMode: .common)
step()
RunLoop.main.run()
