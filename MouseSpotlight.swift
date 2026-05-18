// MouseSpotlight.swift
// Double-tap the right Command key to reveal the mouse cursor with
// shrinking animated concentric red circles.
//
// Build:  swiftc -O -o MouseSpotlight MouseSpotlight.swift -framework Cocoa
// Run:    ./MouseSpotlight
// Quit:   click the status-bar icon → Quit
//
// First run will prompt for Accessibility access in System Settings.

import Cocoa
import QuartzCore

// flagsChanged events report which key changed via keycode.
private let kRightCmdKeycode: Int64 = 54

private let kDoubleTapInterval: TimeInterval  = 0.4
private let kAnimationDuration: CFTimeInterval = 1.1
private let kWindowRemovalDelay: TimeInterval  = kAnimationDuration + 0.6

// Kept alive for the process lifetime; C callback holds an unretained pointer.
var gController: SpotlightController?

private func spotlightController(from ptr: UnsafeMutableRawPointer?) -> SpotlightController? {
    ptr.map { Unmanaged<SpotlightController>.fromOpaque($0).takeUnretainedValue() }
}

// MARK: - CGEventTap callback (C-compatible closure)

private let tapCallback: CGEventTapCallBack = { _, type, event, refcon in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let ctrl = spotlightController(from: refcon) {
            DispatchQueue.main.async { ctrl.reenableTap() }
        }
        return Unmanaged.passRetained(event)
    }

    guard type == .flagsChanged else { return Unmanaged.passRetained(event) }

    // Check maskCommand first (cheap) before reading the keycode field.
    // maskCommand set = key-down; absent = key-up. Keycode 54 = right Command.
    if event.flags.contains(.maskCommand),
       event.getIntegerValueField(.keyboardEventKeycode) == kRightCmdKeycode,
       let ctrl = spotlightController(from: refcon) {
        ctrl.handleRightCmdPress()
    }

    return Unmanaged.passRetained(event)
}

// MARK: - SpotlightController

final class SpotlightController: NSObject {
    private var eventTap: CFMachPort?
    private var permissionTimer: Timer?
    private var lastPressTime: TimeInterval = 0
    private var activeWindows: [OverlayWindow] = []

    // Strong reference so the status item isn't immediately released.
    private var statusItem: NSStatusItem?

    override init() {
        super.init()
        setupStatusBar()
        setupEventTap()
    }

    // MARK: Status bar

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = statusItem?.button {
            btn.image = NSImage(systemSymbolName: "cursorarrow.rays",
                                accessibilityDescription: "Mouse Spotlight")
            btn.toolTip = "Mouse Spotlight — double-tap Right ⌘ to locate cursor"
        }

        let menu = NSMenu()
        let title = NSMenuItem(title: "Mouse Spotlight", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)

        let hint = NSMenuItem(title: "Double-tap Right ⌘ to locate cursor",
                              action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        statusItem?.menu = menu
    }

    @objc private func quit() { NSApplication.shared.terminate(nil) }

    // MARK: Event tap

    private func setupEventTap() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        if AXIsProcessTrustedWithOptions(opts as CFDictionary) {
            createTap()
        } else {
            // Prompt returns false immediately; poll until the user flips the toggle —
            // no relaunch required.
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] t in
                if AXIsProcessTrusted() {
                    t.invalidate()
                    self?.permissionTimer = nil
                    self?.createTap()
                }
            }
        }
    }

    func createTap() {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            print("Could not create CGEventTap. Make sure Accessibility access is granted.")
            return
        }
        eventTap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func reenableTap() {
        if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    // MARK: Double-tap detection

    func handleRightCmdPress() {
        let now = ProcessInfo.processInfo.systemUptime
        if lastPressTime > 0 && (now - lastPressTime) < kDoubleTapInterval {
            lastPressTime = 0
            DispatchQueue.main.async { self.fireAnimation() }
        } else {
            lastPressTime = now
        }
    }

    // MARK: Animation trigger

    private func fireAnimation() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
                        ?? NSScreen.main else { return }

        let local = NSPoint(x: mouse.x - screen.frame.origin.x,
                            y: mouse.y - screen.frame.origin.y)

        let win = OverlayWindow(screen: screen)
        activeWindows.append(win)
        win.play(at: local)

        DispatchQueue.main.asyncAfter(deadline: .now() + kWindowRemovalDelay) { [weak self, weak win] in
            win?.orderOut(nil)
            self?.activeWindows.removeAll { $0 === win }
        }
    }
}

// MARK: - OverlayWindow

/// Full-screen, transparent, click-through window used only for drawing.
final class OverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)
        backgroundColor = .clear
        isOpaque       = false
        hasShadow      = false
        level          = .screenSaver
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        let v = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        v.wantsLayer = true
        contentView = v
    }

    override var canBecomeKey: Bool  { false }
    override var canBecomeMain: Bool { false }

    // MARK: Circle animation

    func play(at center: NSPoint) {
        orderFront(nil)
        guard let root = contentView?.layer else { return }

        let baseTime = CACurrentMediaTime()

        let rings: [(r: CGFloat, delay: Double)] = [
            (60, 0.00),
            (46, 0.08),
            (33, 0.16),
            (21, 0.24),
            (10, 0.32),
        ]

        for ring in rings {
            addRing(to: root, center: center, radius: ring.r,
                    delay: ring.delay, baseTime: baseTime)
        }
    }

    private func addRing(to root: CALayer, center: NSPoint,
                         radius: CGFloat, delay: Double, baseTime: CFTimeInterval) {
        let pad: CGFloat = 2
        let size = radius * 2 + pad * 2

        let sl = CAShapeLayer()
        // Layer is sized so its center == the mouse position.
        // transform.scale therefore shrinks the disk toward the cursor.
        sl.frame = CGRect(x: center.x - radius - pad,
                          y: center.y - radius - pad,
                          width: size, height: size)

        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: pad, y: pad,
                                   width: radius * 2, height: radius * 2))
        sl.path        = path
        sl.fillColor   = NSColor.systemRed.cgColor
        sl.strokeColor = .clear
        sl.opacity     = 0

        root.addSublayer(sl)

        let opAnim      = CAKeyframeAnimation(keyPath: "opacity")
        opAnim.values   = [0.0, 0.88, 0.0]
        opAnim.keyTimes = [0.0, 0.25, 1.0]
        opAnim.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeIn),
        ]

        // easeOut: disk shrinks quickly at first, then decelerates to the cursor.
        let scAnim               = CABasicAnimation(keyPath: "transform.scale")
        scAnim.fromValue         = 1.0
        scAnim.toValue           = 0.0
        scAnim.timingFunction    = CAMediaTimingFunction(name: .easeOut)

        let grp                  = CAAnimationGroup()
        grp.animations           = [opAnim, scAnim]
        grp.duration             = kAnimationDuration
        grp.beginTime            = baseTime + delay
        grp.fillMode             = .both
        grp.isRemovedOnCompletion = false

        sl.add(grp, forKey: nil)
    }
}

// MARK: - App boilerplate

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        gController = SpotlightController()
    }
}

let app      = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
