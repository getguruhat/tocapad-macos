import AppKit
import Combine
import ServiceManagement

/// What the user can change, saved in UserDefaults. (@State needs a macro plugin the
/// command-line toolchain lacks, so the views bind to this.)
final class Settings: ObservableObject {
    private let d: UserDefaults

    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "enabled") } }
    @Published var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    /// What a double tap in each corner does. Saved as JSON, one key per corner.
    @Published var corners: [Corner: CornerAction] {
        didSet {
            for corner in Corner.allCases {
                d.set(try? JSONEncoder().encode(corners[corner] ?? .none), forKey: "corner." + corner.rawValue)
            }
        }
    }
    @Published var cursorFreeze: Bool { didSet { d.set(cursorFreeze, forKey: "cursorFreeze") } }
    @Published var bottomQuarter: Bool { didSet { d.set(bottomQuarter, forKey: "bottomQuarter") } }
    /// Edges do nothing unless Command is down when the slide starts.
    @Published var commandOnly: Bool { didSet { d.set(commandOnly, forKey: "commandOnly") } }
    /// Which trackpad edge each control lives on. Two controls never share an edge: picking a
    /// taken edge moves the other control to the one this control left.
    @Published var volumeSide: EdgeSide {
        didSet {
            d.set(volumeSide.rawValue, forKey: "volumeSide")
            if volumeSide != .off && brightnessSide == volumeSide { brightnessSide = oldValue }
            if volumeSide != .off && dockSide == volumeSide { dockSide = oldValue }
        }
    }
    @Published var brightnessSide: EdgeSide {
        didSet {
            d.set(brightnessSide.rawValue, forKey: "brightnessSide")
            if brightnessSide != .off && volumeSide == brightnessSide { volumeSide = oldValue }
            if brightnessSide != .off && dockSide == brightnessSide { dockSide = oldValue }
        }
    }
    /// The edge that moves through the Dock's apps.
    @Published var dockSide: EdgeSide {
        didSet {
            d.set(dockSide.rawValue, forKey: "dockSide")
            if dockSide != .off && volumeSide == dockSide { volumeSide = oldValue }
            if dockSide != .off && brightnessSide == dockSide { brightnessSide = oldValue }
        }
    }
    @Published var sensitivity: Double { didSet { d.set(sensitivity, forKey: "sensitivity") } }
    @Published var edgeWidth: Double { didSet { d.set(edgeWidth, forKey: "edgeWidth") } }
    /// Ignores edge touches that start just after a key press, so a resting palm can't slide.
    @Published var typingGuard: Bool { didSet { d.set(typingGuard, forKey: "typingGuard") } }
    /// Off hides the menu bar icon; opening TocaPad again from Applications shows the menu.
    @Published var showInMenuBar: Bool { didSet { d.set(showInMenuBar, forKey: "showInMenuBar") } }
    @Published var openAtLogin: Bool {
        didSet {
            guard openAtLogin != (SMAppService.mainApp.status == .enabled) else { return }
            do { openAtLogin ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { NSLog("TocaPad: open at login failed: \(error)") }
        }
    }

    init(defaults: UserDefaults = .standard) {
        d = defaults
        d.register(defaults: ["enabled": true, "haptics": true, "cursorFreeze": true,
                              "bottomQuarter": false, "swapSides": false, "sensitivity": 1.3, "edgeWidth": 0.12,
                              "typingGuard": true, "showInMenuBar": true])
        enabled = d.bool(forKey: "enabled")
        haptics = d.bool(forKey: "haptics")
        var corners: [Corner: CornerAction] = [:]
        for corner in Corner.allCases {
            if let data = d.data(forKey: "corner." + corner.rawValue),
               let action = try? JSONDecoder().decode(CornerAction.self, from: data) {
                corners[corner] = action
            }
        }
        // 0.1.0 had a single Quick mute switch for the top-right corner.
        if corners[.topRight] == nil, d.bool(forKey: "quickMute") {
            corners[.topRight] = CornerAction(kind: .mute)
        }
        self.corners = corners
        cursorFreeze = d.bool(forKey: "cursorFreeze")
        bottomQuarter = d.bool(forKey: "bottomQuarter")
        // 0.1.x had a single Swap sides switch.
        let swapped = d.bool(forKey: "swapSides")
        volumeSide = d.string(forKey: "volumeSide").flatMap(EdgeSide.init) ?? (swapped ? .left : .right)
        brightnessSide = d.string(forKey: "brightnessSide").flatMap(EdgeSide.init) ?? (swapped ? .right : .left)
        // New in this version: the bottom edge, unless another control is already there.
        let bottomTaken = [d.string(forKey: "volumeSide"), d.string(forKey: "brightnessSide")].contains(EdgeSide.bottom.rawValue)
        dockSide = d.string(forKey: "dockSide").flatMap(EdgeSide.init) ?? (bottomTaken ? .off : .bottom)
        sensitivity = d.double(forKey: "sensitivity")
        edgeWidth = d.double(forKey: "edgeWidth")
        typingGuard = d.bool(forKey: "typingGuard")
        commandOnly = d.bool(forKey: "commandOnly")
        showInMenuBar = d.bool(forKey: "showInMenuBar")
        openAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// The live values the menu shows.
final class Status: ObservableObject {
    @Published var volume: Float = 0
    @Published var muted = false
    @Published var volumeAdjustable = true
    @Published var brightness: Float = 0
    @Published var brightnessAdjustable = true
    @Published var trackpads = 0

    func refresh() {
        volume = Volume.level
        muted = Volume.isMuted
        volumeAdjustable = Volume.isAdjustable
        brightness = Brightness.level
        brightnessAdjustable = Brightness.isAdjustable
    }
}

enum Control { case volume, brightness, dock }

/// A trackpad edge a control can sit on.
enum EdgeSide: String, CaseIterable, Identifiable {
    case off, left, right, top, bottom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: Strings.current.sideOff
        case .left: Strings.current.sideLeft
        case .right: Strings.current.sideRight
        case .top: Strings.current.sideTop
        case .bottom: Strings.current.sideBottom
        }
    }
    /// Top and bottom edges slide sideways; left and right slide up and down.
    var horizontal: Bool { self == .top || self == .bottom }
}

/// Turns one finger sliding along a trackpad edge into volume or brightness changes or a
/// move through the Dock's apps, and a double tap in a corner into that corner's action.
final class EdgeEngine {
    private let settings: Settings
    private let status: Status
    private let hud: HUD
    private let dock = DockSwitcher()

    /// One finger being followed on one trackpad.
    private struct Track {
        var id: Int32
        var startX: Float, startY: Float
        var lastX: Float, lastY: Float
        var startTime: Double
        var moved: Float = 0
        var control: Control?
        var horizontal = false
        var active = false
        var value: Float = 0
        var step = 0
        /// Travel not yet turned into a move along the Dock.
        var travel: Float = 0
        var cursor: CGPoint
    }

    private var tracks: [UnsafeMutableRawPointer: Track] = [:]
    /// Trackpads that had two or more fingers down; ignored until every finger lifts.
    private var blocked: Set<UnsafeMutableRawPointer> = []
    private var lastTap: (time: Double, x: Float, y: Float, corner: Corner)?
    private var frozen = false

    /// Steps a slide snaps a haptic tick to, like the 16 steps of the volume keys.
    private let steps: Float = 16

    init(settings: Settings, status: Status, hud: HUD) {
        self.settings = settings
        self.status = status
        self.hud = hud
    }

    func handle(device: UnsafeMutableRawPointer, touches: [Touch], time: Double) {
        let down = touches.filter(\.touching)
        guard settings.enabled else { end(device); return }

        if down.isEmpty {
            if let t = tracks[device], !blocked.contains(device) {
                if t.active && t.control == .dock {
                    dock.commit()
                    tracks[device] = nil  // Committed, so end() has nothing to cancel.
                }
                checkTap(t, time: time)
            }
            end(device)
            blocked.remove(device)
            return
        }
        if down.count > 1 || blocked.contains(device) {
            end(device)
            blocked.insert(device)
            return
        }

        let f = down[0]
        guard var t = tracks[device], t.id == f.id else {
            end(device)
            let zone = zone(atX: f.x, y: f.y)
            tracks[device] = Track(id: f.id, startX: f.x, startY: f.y, lastX: f.x, lastY: f.y, startTime: time,
                                   control: zone?.control, horizontal: zone?.side.horizontal ?? false,
                                   cursor: CGEvent(source: nil)?.location ?? .zero)
            return
        }

        let dx = f.x - t.startX, dy = f.y - t.startY
        t.moved = max(t.moved, (dx * dx + dy * dy).squareRoot())

        // Along the edge and across it, in trackpad units.
        let along = t.horizontal ? dx : dy, across = t.horizontal ? dy : dx
        if let control = t.control, !t.active {
            // The Dock takes a longer slide, since letting go opens an app.
            let needed: Float = control == .dock ? 0.05 : 0.025
            if abs(along) > needed && abs(along) > abs(across) * 1.3 {
                // Without Command this is just the pointer.
                if settings.commandOnly && !NSEvent.modifierFlags.contains(.command) {
                    t.control = nil
                    tracks[device] = t
                    return
                }
                // A pressed trackpad is a drag, not a slide through the Dock.
                if control == .dock && (CGEventSource.buttonState(.combinedSessionState, button: .left) || !dock.begin()) {
                    t.control = nil
                    tracks[device] = t
                    return
                }
                t.active = true
                switch control {
                case .volume: t.value = Volume.isMuted ? 0 : Volume.level
                case .brightness: t.value = Brightness.level
                case .dock: break
                }
                t.step = Int((t.value * steps).rounded())
                t.lastX = f.x
                t.lastY = f.y
                if settings.cursorFreeze { freeze(at: t.cursor) }
                if control != .dock { show(control, t.value) }
            } else if abs(across) > (t.horizontal ? 0.09 : 0.06) {
                t.control = nil  // Moving away from the edge is just the pointer.
            }
        }

        if t.active && t.control == .dock {
            t.travel += t.horizontal ? f.x - t.lastX : f.y - t.lastY
            // Trackpad travel per app: about 6% at the default sensitivity.
            let stride = 0.08 / Float(settings.sensitivity)
            let moves = Int(t.travel / stride)
            if moves != 0 {
                if dock.move(moves) {
                    t.travel -= Float(moves) * stride
                    if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
                } else {
                    t.travel = 0  // At an end, so sliding back responds at once.
                }
            }
            if frozen { CGWarpMouseCursorPosition(t.cursor) }
        } else if t.active, let control = t.control {
            let fine = NSEvent.modifierFlags.contains([.shift, .option])
            let gain = Float(settings.sensitivity) * (fine ? 0.25 : 1)
            let delta = t.horizontal ? f.x - t.lastX : f.y - t.lastY
            t.value = min(max(t.value + delta * gain, 0), 1)
            apply(control, t.value)
            let step = Int((t.value * steps).rounded())
            if step != t.step {
                t.step = step
                if settings.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            }
            show(control, t.value)
            if frozen { CGWarpMouseCursorPosition(t.cursor) }
        }
        t.lastX = f.x
        t.lastY = f.y
        tracks[device] = t
    }

    /// Which control an edge touch starts, if any, and the edge it is on.
    private func zone(atX x: Float, y: Float) -> (control: Control, side: EdgeSide)? {
        if settings.typingGuard && Self.secondsSinceKeyPress < Self.typingPause { return nil }
        let w = Float(settings.edgeWidth)
        var best: (control: Control, side: EdgeSide, distance: Float)?
        for (control, side) in [(Control.volume, settings.volumeSide), (.brightness, settings.brightnessSide), (.dock, settings.dockSide)] {
            if side == .off { continue }
            if settings.bottomQuarter && !side.horizontal && y > 0.25 { continue }
            // Distance from the edge as a share of the trackpad's width, so a top or bottom
            // strip is as thick under the finger as a side one.
            let distance: Float
            switch side {
            case .left: distance = x
            case .right: distance = 1 - x
            case .bottom: distance = y / Self.aspect
            case .top: distance = (1 - y) / Self.aspect
            case .off: continue
            }
            if distance < w && distance < (best?.distance ?? .infinity) { best = (control, side, distance) }
        }
        return best.map { ($0.control, $0.side) }
    }

    /// Width over height of a Mac trackpad, near enough for every model.
    private static let aspect: Float = 1.6

    /// How long after a key press an edge touch counts as a palm.
    private static let typingPause: Double = 0.8

    /// Read from the window server's event counters; needs no Input Monitoring access.
    private static var secondsSinceKeyPress: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }

    private func apply(_ control: Control, _ value: Float) {
        switch control {
        case .volume:
            Volume.level = value
            status.volume = value
            status.muted = Volume.isMuted
        case .brightness:
            Brightness.level = value
            status.brightness = value
        case .dock:
            break
        }
    }

    private func show(_ control: Control, _ value: Float) {
        switch control {
        case .volume:
            hud.show(kind: .volume, value: value, muted: false, unavailable: !Volume.isAdjustable)
        case .brightness:
            hud.show(kind: .brightness, value: value, muted: false, unavailable: !Brightness.isAdjustable)
        case .dock:
            break
        }
    }

    /// A quick tap that barely moved, in a corner that has an action. A second one within
    /// 0.4s at the same spot runs it. With tap to click on, the same double tap is also a
    /// double-click wherever the pointer is, which is why every corner starts empty.
    private func checkTap(_ t: Track, time: Double) {
        guard !t.active, time - t.startTime < 0.25, t.moved < 0.015,
              let corner = Corner.at(x: t.startX, y: t.startY),
              let action = settings.corners[corner], action.isSet else { lastTap = nil; return }
        if let first = lastTap, first.corner == corner, time - first.time < 0.4,
           abs(t.startX - first.x) < 0.04, abs(t.startY - first.y) < 0.04 {
            lastTap = nil
            run(action)
        } else {
            lastTap = (time, t.startX, t.startY, corner)
        }
    }

    private func run(_ action: CornerAction) {
        if action.kind == .mute {
            let muted = !Volume.isMuted
            Volume.isMuted = muted
            status.muted = muted
            hud.show(kind: .volume, value: Volume.level, muted: muted, unavailable: !Volume.isAdjustable)
            return
        }
        if action.needsAccessibility && !Actions.trusted {
            hud.message(symbol: "lock.shield", title: Strings.current.needsAccessHUD)
            return
        }
        Actions.run(action)
        // Actions that open something on screen speak for themselves.
        if [.playPause, .nextTrack, .previousTrack, .shortcut].contains(action.kind) {
            hud.message(symbol: action.symbol, title: action.title)
        }
    }

    /// Forgets every finger, for when the trackpads are listened to again.
    func reset() {
        tracks.removeAll()
        blocked.removeAll()
        lastTap = nil
        dock.cancel()
        if frozen { unfreeze() }
    }

    private func end(_ device: UnsafeMutableRawPointer) {
        if let t = tracks[device], t.active, t.control == .dock { dock.cancel() }
        tracks[device] = nil
        if frozen && !tracks.values.contains(where: \.active) { unfreeze() }
    }

    /// Holds the pointer still while a finger slides along the edge.
    private func freeze(at point: CGPoint) {
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(0)
        frozen = true
    }

    private func unfreeze() {
        CGAssociateMouseAndMouseCursorPosition(1)
        frozen = false
    }
}
