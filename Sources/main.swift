/*
        *           .                  *          .
       .          .-'''''''''''''''''''-.       *
          *    .-'                       '-.            .
             .'                             '.
            /      \______/     \______/      \     *
      .    |        ' ' ' '      ' ' ' '       |
~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
      ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
            ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
                  ~~~~~~~~~~~~~~~~~~~~~~
                       ~~~~~~~~~~~~

                       S U N D O W N
                  give your eyes a break
*/

import AppKit
import CoreAudio
import IOKit.pwr_mgt
import ServiceManagement

// MARK: - Tuning
// Change anything here to taste, then run ./make-app.sh again.

let intervalChoices = [15, 20, 30, 45, 60]  // minutes of active screen time until a break
let defaultIntervalMinutes = 20
let intervalKey = "intervalMinutes"
let offKey = "turnedOff"
let statsDayKey = "statsDay", statsTakenKey = "statsTaken", statsSkippedKey = "statsSkipped"
let breakSeconds = 20             // length of a break; Esc ends it early
let awayResetSeconds = 5.0 * 60   // idle this long already counts as a break
let typingPauseSeconds = 3.0      // wait for a pause in typing before blurring
let maxTypingWaitSeconds = 2.0 * 60  // ...but no longer than this

/// Shown on every break so anyone glancing at the screen knows what is going on.
let breakHeadline = "Give your eyes a break – look far away"

/// One is picked at random for each break, never the same twice in a row.
let breakMessages: [(emoji: String, text: String)] = [
    ("🌅", "Even the sun clocks out once a day."),
    ("🪟", "The window has better graphics than this screen."),
    ("⛵", "Spot a ship on the horizon. Imaginary ones count."),
    ("☁️", "Pick a cloud and watch it drift."),
    ("🦒", "Giraffe mode: see as far as you can."),
    ("🐦", "Find the farthest bird, roof or tree."),
    ("🔭", "Captain, scan the horizon!"),
    ("🏝️", "Picture a beach. Now look that far."),
    ("👀", "Your eyes called. They want to see far things."),
    ("🦉", "Owl mode: stare calmly into the distance."),
    ("🎈", "Follow an imaginary balloon as it floats away."),
    ("🗺️", "Explorer break: find the farthest point in sight."),
    ("🐈", "Blink slowly. Like a cat."),
    ("💧", "Blink a few times. Your eyes will thank you."),
    ("🌊", "Let your gaze drift out to sea."),
    ("🏔️", "Find the farthest thing you can see. Farther. Yes, that one."),
    ("🐌", "No rush. The screen will still be here."),
    ("🛰️", "Satellites look far away all day. Your turn."),
    ("☕", "Sip something. Look at something far."),
    ("🌳", "Say hi to the farthest tree you can see."),
]

func nextMessageIndex(after last: Int?) -> Int {
    var i = Int.random(in: 0..<breakMessages.count)
    if i == last { i = (i + 1) % breakMessages.count }
    return i
}

// MARK: - Logic (pure, covered by --selftest)

struct Schedule {
    enum Action { case none, startBreak }
    var active = 0.0
    var workSeconds = defaultIntervalMinutes * 60
    var typingWait = 0.0  // time spent waiting for a pause in typing once a break is due

    /// - `elapsed`: real time since the last tick. macOS throttles background timers (App Nap)
    ///   and fires none during sleep, so counting ticks would drift.
    /// - `away`: screen locked or display asleep, i.e. certainly not looking at it.
    /// - `screenKeptOn`: an app keeps the display awake (video playback), so no input is not "away".
    /// - `hold`: paused, a call or a presentation; only asked once a break is due. Holds as long as it lasts.
    mutating func tick(idle: Double, elapsed: Double = 1, away: Bool = false, screenKeptOn: Bool = false,
                       hold: @autoclosure () -> Bool) -> Action {
        let idleAway = idle >= awayResetSeconds && !screenKeptOn
        if away || idleAway || elapsed >= awayResetSeconds { reset(); return .none }
        active += elapsed
        guard active >= Double(workSeconds) else { return .none }
        guard !hold() else { typingWait = 0; return .none }
        // Wait for a pause in typing, but not forever.
        if idle < typingPauseSeconds && typingWait < maxTypingWaitSeconds {
            typingWait += elapsed
            return .none
        }
        typingWait = 0
        return .startBreak
    }

    mutating func reset() {
        active = 0
        typingWait = 0
    }
}

/// Breaks taken and skipped today; starts over on a new day.
struct DayStats {
    var day: String
    var taken = 0
    var skipped = 0

    mutating func record(skipped wasSkipped: Bool, on today: String) {
        if day != today { self = DayStats(day: today) }
        if wasSkipped { skipped += 1 } else { taken += 1 }
    }

    func summary(on today: String) -> String {
        let t = day == today ? self : DayStats(day: today)
        return "Today: \(t.taken) break\(t.taken == 1 ? "" : "s") · \(t.skipped) skipped"
    }
}

struct Countdown {
    var remaining = Double(breakSeconds)

    /// Counts down in real time whatever you do; only Esc ends a break early.
    mutating func tick(elapsed: Double = 1) -> Bool {
        remaining -= elapsed
        return remaining <= 0
    }

    var secondsLeft: Int { max(0, Int(remaining.rounded(.up))) }
}

// MARK: - System signals

func idleSeconds() -> Double {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}

/// True while any app records from the default input device, i.e. during a call.
// note: mic only; camera-only use (no mic) is not detected
func micInUse() -> Bool {
    var addr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var device = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr
    else { return false }

    addr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
    var running: UInt32 = 0
    size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr else { return false }
    return running != 0
}

/// Screen locked or display asleep.
func screenLockedOrAsleep() -> Bool {
    if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return true }
    let session = CGSessionCopyCurrentDictionary() as? [String: Any]
    return (session?["CGSSessionScreenIsLocked"] as? Bool) == true
}

/// True while some app keeps the display from sleeping, which video players do during playback.
// note: tools like caffeinate or Amphetamine trigger this too; then only lock or display sleep reset the timer
func someAppKeepsScreenOn() -> Bool {
    var status: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
          let counts = status?.takeRetainedValue() as? [String: Int] else { return false }
    return (counts["PreventUserIdleDisplaySleep"] ?? 0) > 0 || (counts["NoDisplaySleepAssertion"] ?? 0) > 0
}

let presentationApps: Set<String> = ["com.apple.iWork.Keynote", "com.microsoft.Powerpoint"]

/// True while mirroring to another display (projector) or while Keynote/PowerPoint fills a whole screen.
// note: browser-based slides (Google Slides) are only caught when mirrored
func presenting() -> Bool {
    if CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0 { return true }
    guard let app = NSWorkspace.shared.frontmostApplication,
          let id = app.bundleIdentifier, presentationApps.contains(id) else { return false }
    let screenSizes = NSScreen.screens.map(\.frame.size)
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    return windows.contains { window in
        guard (window[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return false }
        return screenSizes.contains(rect.size)
    }
}

// MARK: - UI

var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

/// The menu bar glyph: the closed, resting eye from the app icon. Template, so macOS tints it;
/// when paused it is drawn faded (the title next to it says "off" or "until …").
func closedEyeGlyph(faded: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        NSColor.black.withAlphaComponent(faded ? 0.4 : 1).setStroke()
        let lid = NSBezierPath()
        lid.move(to: NSPoint(x: 2, y: 7))
        lid.curve(to: NSPoint(x: 16, y: 7), controlPoint1: NSPoint(x: 5, y: 12.5), controlPoint2: NSPoint(x: 13, y: 12.5))
        lid.lineWidth = 1.7
        lid.lineCapStyle = .round
        lid.stroke()
        // lashes hanging from the lid
        for (x0, y0, x1, y1) in [(4.6, 9.9, 3.4, 12.2), (7.4, 11.1, 6.9, 13.7), (10.6, 11.1, 11.1, 13.7), (13.4, 9.9, 14.6, 12.2)] {
            let lash = NSBezierPath()
            lash.move(to: NSPoint(x: x0, y: y0))
            lash.line(to: NSPoint(x: x1, y: y1))
            lash.lineWidth = 1.4
            lash.lineCapStyle = .round
            lash.stroke()
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = faded ? "Sundown paused" : "Sundown"
    return image
}

let activeMenuIcon = closedEyeGlyph(faded: false)
let pausedMenuIcon = closedEyeGlyph(faded: true)

final class OverlayWindow: NSWindow {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onEscape?() }  // Esc
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var schedule = Schedule()
    private var countdown: Countdown?
    private var overlays: [(window: OverlayWindow, label: NSTextField)] = []
    private var previousApp: NSRunningApplication?
    private var messageIndex: Int?
    private var suspendedUntil: Date?  // .distantFuture = turned off until resumed
    private var lastTick = Date()
    private var stats = DayStats(day: "")
    private let suspendItem = NSMenuItem(title: "", action: #selector(toggleSuspend), keyEquivalent: "a")
    private let offItem = NSMenuItem(title: "Turn off until I resume", action: #selector(turnOff), keyEquivalent: "")
    private let statsItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.imagePosition = .imageLeading
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: offKey) { suspendedUntil = .distantFuture }
        stats = DayStats(day: defaults.string(forKey: statsDayKey) ?? "",
                         taken: defaults.integer(forKey: statsTakenKey),
                         skipped: defaults.integer(forKey: statsSkippedKey))

        let menu = NSMenu()
        statsItem.isEnabled = false
        menu.addItem(statsItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Take a break now", action: #selector(breakNow), keyEquivalent: "p"))
        menu.addItem(suspendItem)
        menu.addItem(offItem)
        menu.addItem(.separator())

        let saved = UserDefaults.standard.integer(forKey: intervalKey)  // 0 when never set
        schedule.workSeconds = (intervalChoices.contains(saved) ? saved : defaultIntervalMinutes) * 60
        let intervalMenu = NSMenu()
        for minutes in intervalChoices {
            let item = NSMenuItem(title: "\(minutes) minutes", action: #selector(setInterval(_:)), keyEquivalent: "")
            item.tag = minutes
            item.state = minutes * 60 == schedule.workSeconds ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalItem = NSMenuItem(title: "Break every", action: nil, keyEquivalent: "")
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)  // keep ticking while the menu is open
        updateStatus()
    }

    private func tick() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        let idle = idleSeconds()
        if countdown != nil {
            if countdown!.tick(elapsed: elapsed) { endBreak(skipped: false) } else { updateOverlay() }
            return
        }
        if let until = suspendedUntil, until <= Date() { suspendedUntil = nil }
        // Suspended works like a call: active time keeps counting, the break waits until it ends.
        let action = schedule.tick(
            idle: idle, elapsed: elapsed,
            away: screenLockedOrAsleep(), screenKeptOn: someAppKeepsScreenOn(),
            hold: suspendedUntil != nil || micInUse() || presenting())
        if action == .startBreak { startBreak() }
        updateStatus()
    }

    private func updateStatus() {
        let suspended = suspendedUntil != nil
        statusItem.button?.image = suspended ? pausedMenuIcon : activeMenuIcon
        if let until = suspendedUntil {
            statusItem.button?.title = until == .distantFuture
                ? " off" : " until \(until.formatted(date: .omitted, time: .shortened))"
            suspendItem.title = "Resume"
        } else {
            let minutesLeft = max(0, Int(((Double(schedule.workSeconds) - schedule.active) / 60).rounded(.up)))
            // due but held (typing, call, presenting): show the eye alone, not "0"
            statusItem.button?.title = minutesLeft > 0 ? " \(minutesLeft)" : ""
            suspendItem.title = "Pause for 1 hour"
        }
        offItem.isHidden = suspended
        statsItem.title = stats.summary(on: today())
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    private func today() -> String { Date().formatted(.iso8601.year().month().day()) }

    private func recordBreak(skipped: Bool) {
        stats.record(skipped: skipped, on: today())
        let defaults = UserDefaults.standard
        defaults.set(stats.day, forKey: statsDayKey)
        defaults.set(stats.taken, forKey: statsTakenKey)
        defaults.set(stats.skipped, forKey: statsSkippedKey)
    }

    @objc private func turnOff() {
        suspendedUntil = .distantFuture
        UserDefaults.standard.set(true, forKey: offKey)  // stays off across restarts
        updateStatus()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Couldn't change Open at Login"
            alert.runModal()
        }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        updateStatus()
    }

    @objc private func breakNow() { startBreak() }

    @objc private func setInterval(_ sender: NSMenuItem) {
        schedule.workSeconds = sender.tag * 60
        UserDefaults.standard.set(sender.tag, forKey: intervalKey)
        sender.menu?.items.forEach { $0.state = $0 == sender ? .on : .off }
        updateStatus()
    }

    @objc private func toggleSuspend() {
        suspendedUntil = suspendedUntil == nil ? Date().addingTimeInterval(60 * 60) : nil
        UserDefaults.standard.set(false, forKey: offKey)
        updateStatus()
    }

    private func startBreak() {
        guard countdown == nil else { return }
        countdown = Countdown()
        messageIndex = nextMessageIndex(after: messageIndex)
        previousApp = NSWorkspace.shared.frontmostApplication

        overlays = NSScreen.screens.map { screen in
            let window = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.alphaValue = 0
            window.onEscape = { [weak self] in self?.endBreak(skipped: true) }

            let blur = NSVisualEffectView()
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active

            let label = NSTextField(labelWithString: "")
            label.alignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            blur.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: blur.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: blur.centerYAnchor),
            ])

            window.contentView = blur
            window.setFrame(screen.frame, display: true)
            window.orderFrontRegardless()
            return (window, label)
        }
        updateOverlay()

        NSApp.activate(ignoringOtherApps: true)  // so Esc reaches the overlay
        overlays.first?.window.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0 : 1.5
            overlays.forEach { $0.window.animator().alphaValue = 1 }
        }
    }

    private func updateOverlay() {
        guard let remaining = countdown?.secondsLeft, let index = messageIndex else { return }
        let message = breakMessages[index]
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 18
        func part(_ s: String, _ font: NSFont, _ color: NSColor = .labelColor) -> NSAttributedString {
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: center])
        }
        let text = NSMutableAttributedString()
        text.append(part("\(message.emoji)\n", .systemFont(ofSize: 96)))
        text.append(part("\(breakHeadline)\n", .systemFont(ofSize: 40, weight: .semibold)))
        text.append(part("\(message.text)\n", .systemFont(ofSize: 28, weight: .regular), .secondaryLabelColor))
        text.append(part("\(remaining)\n", .monospacedDigitSystemFont(ofSize: 28, weight: .medium)))
        text.append(part("Esc to skip", .systemFont(ofSize: 15), .tertiaryLabelColor))
        overlays.forEach { $0.label.attributedStringValue = text }
    }

    private func endBreak(skipped: Bool) {
        let windows = overlays.map(\.window)
        overlays = []
        countdown = nil
        schedule.reset()
        recordBreak(skipped: skipped)
        updateStatus()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0 : 0.6
            windows.forEach { $0.animator().alphaValue = 0 }
        }, completionHandler: {
            windows.forEach { $0.orderOut(nil) }
        })
        previousApp?.activate()
    }
}

// MARK: - Self-check

func selftest() {
    var s = Schedule()
    for _ in 1..<s.workSeconds { precondition(s.tick(idle: 0.5, hold: false) == .none) }
    precondition(s.tick(idle: 0.5, hold: false) == .none, "due, but mid-typing: wait")
    precondition(s.tick(idle: 5, hold: true) == .none, "due, but in a call: wait")
    precondition(s.tick(idle: 5, hold: false) == .startBreak, "due and paused: break")
    _ = s.tick(idle: awayResetSeconds, hold: false)
    precondition(s.active == 0, "being away counts as a break")

    s = Schedule()
    for _ in 1..<(s.workSeconds / 10) { precondition(s.tick(idle: 5, elapsed: 10, hold: false) == .none) }
    precondition(s.tick(idle: 5, elapsed: 10, hold: false) == .startBreak, "throttled timer still breaks on time")

    s = Schedule()
    _ = s.tick(idle: 5, elapsed: 600, hold: false)
    precondition(s.active == 0, "a long gap between ticks (sleep) counts as a break")

    s = Schedule()
    s.active = 16 * 60
    s.workSeconds = 15 * 60
    precondition(s.tick(idle: 5, hold: false) == .startBreak, "shortening the interval below active time breaks next")

    s = Schedule()
    s.workSeconds = 60 * 60
    for _ in 0..<(20 * 60 + 5) { precondition(s.tick(idle: 5, hold: false) == .none, "longer interval: no break at 20 min") }

    s = Schedule()
    s.active = 600
    _ = s.tick(idle: 2, away: true, hold: false)
    precondition(s.active == 0, "locked screen or sleeping display counts as a break")

    s = Schedule()
    s.active = 600
    precondition(s.tick(idle: awayResetSeconds + 60, screenKeptOn: true, hold: false) == .none)
    precondition(s.active == 601, "watching a video without input still counts as screen time")

    s = Schedule()
    var asked = false
    _ = s.tick(idle: 5, hold: { asked = true; return false }())
    precondition(!asked, "call/presentation checks only run once a break is due")
    s.active = Double(s.workSeconds)
    precondition(s.tick(idle: 5, hold: true) == .none, "presenting: wait")

    s = Schedule()
    s.active = Double(s.workSeconds)
    for _ in 0..<Int(maxTypingWaitSeconds) { precondition(s.tick(idle: 0.5, hold: false) == .none, "typing: wait a bit") }
    precondition(s.tick(idle: 0.5, hold: false) == .startBreak, "nonstop typing still gets a break after the cap")

    s = Schedule()
    s.active = Double(s.workSeconds)
    for _ in 0..<Int(maxTypingWaitSeconds) { _ = s.tick(idle: 0.5, hold: true) }
    precondition(s.tick(idle: 0.5, hold: false) == .none, "time in a call doesn't count toward the typing cap")

    var stats = DayStats(day: "2026-12-05")
    stats.record(skipped: false, on: "2026-12-05")
    stats.record(skipped: true, on: "2026-12-05")
    precondition(stats.summary(on: "2026-12-05") == "Today: 1 break · 1 skipped")
    precondition(stats.summary(on: "2026-12-06") == "Today: 0 breaks · 0 skipped", "a new day starts at zero")
    stats.record(skipped: false, on: "2026-12-06")
    precondition(stats.taken == 1 && stats.skipped == 0, "recording on a new day drops yesterday")

    var c = Countdown()
    precondition(c.secondsLeft == breakSeconds)
    for _ in 1..<breakSeconds { precondition(!c.tick()) }
    precondition(c.secondsLeft == 1, "counts down one per second, input or not")
    precondition(c.tick(), "break ends after breakSeconds")

    c = Countdown()
    precondition(!c.tick(elapsed: 0.4) && c.secondsLeft == breakSeconds, "partial seconds round up on screen")
    precondition(c.tick(elapsed: 30), "a long gap (e.g. sleep) ends the break")

    var last: Int? = nil
    for _ in 0..<1000 {
        let next = nextMessageIndex(after: last)
        precondition(breakMessages.indices.contains(next) && next != last, "messages vary and stay in range")
        last = next
    }
    print("selftest ok")
}

// MARK: - Main

if CommandLine.arguments.contains("--selftest") {
    selftest()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
app.run()
