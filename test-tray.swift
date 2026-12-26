// Driver for test-tray.sh: presses Twin's controls through Accessibility and looks at the result from outside.
// Usage: driver <Twin pid> <output folder> <home folder> <fixture app> <controls, terminal or mouse>
import AppKit

let arguments = CommandLine.arguments
let twin = pid_t(arguments[1])!, output = arguments[2], home = arguments[3], fixture = arguments[4], part = arguments[5]
let executable = "\(output)/\(fixture).app/Contents/MacOS/\(fixture)"
let startFront = NSWorkspace.shared.frontmostApplication

// MARK: Report

var checks: [[String: Any]] = []
func check(_ name: String, _ pass: Bool, _ detail: String = "") {
    checks.append(["check": name, "pass": pass, "detail": detail])
    print("\(pass ? "ok  " : "FAIL") \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    fflush(stdout)
}
func finish() -> Never {
    let pass = checks.allSatisfy { $0["pass"] as? Bool == true }
    let report: [String: Any] = ["pass": pass, "date": ISO8601DateFormatter().string(from: Date()), "checks": checks]
    let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    FileManager.default.createFile(atPath: output + "/report.json", contents: data)
    startFront?.activate(options: [.activateIgnoringOtherApps])
    exit(pass ? 0 : 1)
}
func pump(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
@discardableResult
func until(_ limit: Double = 5, _ condition: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(limit)
    while Date() < end {
        if condition() { return true }
        pump(0.02)
    }
    return condition()
}

// MARK: Accessibility

func attribute<T>(_ name: String, _ element: AXUIElement) -> T? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value as? T
}
func frame(_ element: AXUIElement) -> CGRect {
    var origin = CGPoint.zero, size = CGSize.zero
    if let value: AXValue = attribute(kAXPositionAttribute, element) { AXValueGetValue(value, .cgPoint, &origin) }
    if let value: AXValue = attribute(kAXSizeAttribute, element) { AXValueGetValue(value, .cgSize, &size) }
    return CGRect(origin: origin, size: size)
}
func descendants(_ element: AXUIElement) -> [AXUIElement] {
    let children: [AXUIElement] = attribute(kAXChildrenAttribute, element) ?? []
    return children.flatMap { [$0] + descendants($0) }
}
func label(_ element: AXUIElement) -> String {
    let title: String? = attribute(kAXTitleAttribute, element), description: String? = attribute(kAXDescriptionAttribute, element)
    return [title, description].compactMap { $0 }.first { !$0.isEmpty } ?? ""
}
func role(_ element: AXUIElement) -> String { attribute(kAXRoleAttribute, element) ?? "" }
/// A press that opens a menu answers only when the menu closes, so it does not wait.
func press(_ element: AXUIElement, wait: Bool = true) {
    AXUIElementSetMessagingTimeout(element, wait ? 3 : 0.3)
    AXUIElementPerformAction(element, kAXPressAction as CFString)
}

let twinApp = AXUIElementCreateApplication(twin)
var icon: AXUIElement? {
    let bar: AXUIElement? = attribute("AXExtrasMenuBar", twinApp)
    return bar.flatMap { (attribute(kAXChildrenAttribute, $0) as [AXUIElement]?)?.first }
}
struct Window { let number: Int, layer: Int, frame: CGRect }
func windows(_ pid: pid_t) -> [Window] {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]])
        .filter { $0["kCGWindowOwnerPID"] as? pid_t == pid }
        .map { Window(number: $0["kCGWindowNumber"] as! Int, layer: $0["kCGWindowLayer"] as! Int, frame: CGRect(dictionaryRepresentation: $0["kCGWindowBounds"] as! CFDictionary)!) }
        .filter { $0.frame.height > 60 }
}
/// The list is Twin's only window above the normal layer that is not a menu: it has the "Settings" button.
var list: AXUIElement? {
    (attribute(kAXWindowsAttribute, twinApp) as [AXUIElement]?)?.first { window in descendants(window).contains { label($0) == "Settings" } }
}
func rows() -> [AXUIElement] { list.map { descendants($0).filter { role($0) == kAXButtonRole && !["Settings", "New", "More"].contains(label($0)) } } ?? [] }
func row(_ name: String) -> AXUIElement? { rows().first { label($0) == name } }
func value(_ name: String) -> String { row(name).flatMap { attribute(kAXValueAttribute, $0) } ?? "no row" }
func openList() {
    if list == nil { pump(0.3) }  // it can have closed just now, and Twin ignores the icon for 0.2 s after that
    if list == nil, let icon { press(icon) }
    if !until(3, { list != nil && !rows().isEmpty }) { check("the list opens", false, "no list"); finish() }
}
func clickRow(_ name: String) {
    openList()
    guard let found = row(name) else { check("row \(name) exists", false, "\(rows().map(label))"); finish() }
    press(found)
}
/// The titles of the menu that a button opens, then one of them pressed, or the menu closed.
func menu(_ button: AXUIElement, choose: String? = nil) -> [String] {
    press(button, wait: false)
    var items: [AXUIElement] = []
    until(3) { items = descendants(twinApp).filter { role($0) == kAXMenuItemRole && frame($0).height > 0 && isInOpenMenu($0) }; return !items.isEmpty }
    let titles = items.map(label).filter { !$0.isEmpty }
    if let choose, let item = items.first(where: { label($0) == choose }) { press(item, wait: false) } else { key(53) }
    pump(0.3)
    return titles
}
/// Not an item of the (hidden) main menu.
func isInOpenMenu(_ element: AXUIElement) -> Bool {
    var parent: AXUIElement? = element
    while let current = parent {
        if role(current) == kAXMenuBarRole { return false }
        parent = attribute(kAXParentAttribute, current)
    }
    return true
}
func moreMenu(_ name: String, choose: String? = nil) -> [String] {
    openList()
    guard let found = row(name) else { return ["no row \(name)"] }
    guard let more = descendants(found).first(where: { label($0) == "More" }) else { return [] }
    return menu(more, choose: choose)
}
/// Fills the first text field of Twin's open dialog and presses a button.
func answerDialog(_ button: String, name: String) -> String {
    var dialog: AXUIElement?
    until(4) {
        dialog = (attribute(kAXWindowsAttribute, twinApp) as [AXUIElement]?)?.first { window in descendants(window).contains { role($0) == kAXButtonRole && label($0) == button } }
        return dialog != nil && front() == twin
    }
    guard let dialog else { return "no dialog" }
    let isInFront = front() == twin, parts = descendants(dialog)
    guard let field = parts.first(where: { [kAXTextFieldRole, kAXComboBoxRole].contains(role($0)) }), let action = parts.first(where: { label($0) == button }) else { return "no field" }
    AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, name as CFString)
    press(action); pump(0.3)
    return isInFront ? "in front" : "behind"
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = flags; event.post(tap: .cghidEventTap); pump(0.03)
    }
    // macOS keeps the flags of the last key event: without a release, each later click on this Mac is a Control-click.
    for (flag, modifier) in [(CGEventFlags.maskControl, CGKeyCode(59)), (.maskAlternate, 58)] where flags.contains(flag) {
        let release = CGEvent(keyboardEventSource: nil, virtualKey: modifier, keyDown: false)!
        release.flags = []; release.post(tap: .cghidEventTap); pump(0.03)
    }
}
func picture(_ name: String, _ number: Int) {
    let tool = Process()
    tool.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    tool.arguments = ["-x", "-o", "-l", "\(number)", "\(output)/\(name).png"]
    try? tool.run(); tool.waitUntilExit()
}

// MARK: Fixture processes

func run(_ tool: String, _ arguments: [String], home: String? = nil) -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    if let home { process.environment = ProcessInfo.processInfo.environment.merging(["CFFIXED_USER_HOME": home]) { $1 } }
    process.standardOutput = pipe
    try? process.run()
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}
/// Running fixture apps: the copy's data folder name, or the app's own name for the normal app → pids.
func running() -> [String: [pid_t]] {
    var found: [String: [pid_t]] = [:]
    for line in run("/bin/ps", ["-axwwE", "-o", "pid=,command="]).split(separator: "\n") {
        let words = line.drop { $0 == " " }
        guard let space = words.firstIndex(of: " "), let pid = pid_t(words[..<space]) else { continue }
        let command = words[words.index(after: space)...]
        guard command == executable || command.hasPrefix(executable + " ") else { continue }
        let copy = command.components(separatedBy: "/Twin Clones/").dropFirst().first?.components(separatedBy: "/").first
        found[copy ?? fixture, default: []].append(pid)
    }
    return found
}
func summary(_ found: [String: [pid_t]]) -> String { found.keys.sorted().map { "\($0) ×\(found[$0]!.count)" }.joined(separator: ", ") }
func front() -> pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1 }
func opensOnly(_ check_: String, _ name: String, _ action: () -> Void) -> pid_t {
    let before = running()
    action()
    until(10) { running()[name] != nil }
    pump(0.7)  // time for an unwanted second app
    let after = running()
    var expected = before; expected[name] = after[name]
    let pid = after[name]?.first ?? -1
    check(check_, after[name]?.count == 1 && after == expected, summary(after))
    check("\(check_), and is in front", until(3) { front() == pid }, "front \(front()), app \(pid)")
    return pid
}

// MARK: The mouse

func mouse(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
    pump(0.02)
}
func point(at point: CGPoint) {
    mouse(.mouseMoved, CGPoint(x: point.x - 2, y: point.y)); mouse(.mouseMoved, point); pump(0.25)
}
func click(_ place: CGPoint) { point(at: place); mouse(.leftMouseDown, place); mouse(.leftMouseUp, place); pump(0.2) }
func drag(_ start: CGPoint, _ end: CGPoint) {
    point(at: start); mouse(.leftMouseDown, start)
    for step in 1...20 { let part = CGFloat(step) / 20; mouse(.leftMouseDragged, CGPoint(x: start.x, y: start.y + (end.y - start.y) * part)) }
    pump(0.3); mouse(.leftMouseUp, end); pump(0.5)
}
/// A place in a row, counted from its left or (negative) right edge.
func place(_ name: String, _ x: CGFloat) -> CGPoint {
    guard let found = row(name) else { check("row \(name) exists", false); finish() }
    let box = frame(found)
    return CGPoint(x: x < 0 ? box.maxX + x : box.minX + x, y: box.midY)
}
func center(_ box: CGRect) -> CGPoint { CGPoint(x: box.midX, y: box.midY) }

func testMouse() {
    let anyEvent = CGEventType(rawValue: UInt32.max)!
    guard until(60, { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyEvent) > 5 }) else {
        check("the Mac is free for the mouse test", false, "somebody used it for 60 seconds"); return
    }
    let pointer = CGEvent(source: nil)!.location
    defer { CGWarpMouseCursorPosition(pointer) }
    until(10) { icon != nil && frame(icon!).minY < 40 && frame(icon!).minX > 100 }
    let iconPlace = center(frame(icon!)), names = [2, 3, 4].map { "\(fixture) \($0)" }

    // 14
    click(iconPlace)
    guard until(3, { list != nil }) else {
        check("a click on the icon opens the list", false, "clicked \(iconPlace), icon now \(frame(icon!)), pointer \(CGEvent(source: nil)!.location), Twin windows \(windows(twin).map(\.frame)), front \(front())")
        return
    }
    check("a click on the icon opens the list", true)
    point(at: place(names[0], 80))
    if let window = windows(twin).first { picture("pointed", window.number) }
    _ = opensOnly("a click on a row's name opens only that copy", names[0]) { click(place(names[0], 80)) }
    check("the list closes after a click", list == nil)
    click(iconPlace); until(3) { list != nil }
    _ = opensOnly("a click on a row's icon opens only that copy", names[1]) { click(place(names[1], 28)) }

    // 15
    click(iconPlace); until(3) { list != nil }
    let before = running()
    click(place(names[2], -17))
    let titles = descendants(twinApp).filter { role($0) == kAXMenuItemRole && isInOpenMenu($0) }.map(label).filter { !$0.isEmpty }
    check("a click on … opens the menu", titles == ["Rename Copy…", "Show Data in Finder", "Delete Copy…"], "\(titles)")
    key(53); pump(1)
    check("a click on … opens no app", running() == before, summary(running()))
    check("Esc closes only the menu", list != nil)

    // 16
    if list == nil { click(iconPlace); until(3) { list != nil } }
    click(iconPlace); pump(0.5)
    check("a second click on the icon closes the list", list == nil)
    click(iconPlace); until(3) { list != nil }
    if let copy = running()[names[1]]?.first, let window = windows(copy).first {  // the front window, so the click is harmless
        click(CGPoint(x: window.frame.midX, y: window.frame.midY))
        check("a click outside closes the list", until(2) { list == nil })
    } else { check("a click outside closes the list", false, "no window to click") }

    // 17
    click(iconPlace); until(3) { list != nil }
    let start = running()
    drag(place(names[2], 80), CGPoint(x: place(names[0], 80).x, y: frame(row(names[0])!).minY + 2))
    let wanted = [fixture, names[2], names[0], names[1]]
    check("a drag changes the order", until(3) { Array(rows().map(label).prefix(4)) == wanted }, "\(rows().map(label).prefix(4))")
    check("a drag opens no app", running() == start, summary(running()))
    if let window = windows(twin).first { picture("dragged", window.number) }
    key(53); until(2) { list == nil }
    click(iconPlace); until(3) { list != nil }
    check("the new order stays", Array(rows().map(label).prefix(4)) == wanted, "\(rows().map(label).prefix(4))")
    key(53)
}

// MARK: Terminal copies

/// Presses a button of Twin's open dialog and returns the dialog's texts.
func closeDialog(_ button: String) -> String {
    var found: (texts: String, button: AXUIElement)?
    until(4) {
        for window in (attribute(kAXWindowsAttribute, twinApp) as [AXUIElement]?) ?? [] {
            let parts = descendants(window)
            if let action = parts.first(where: { role($0) == kAXButtonRole && label($0) == button }) {
                found = (parts.compactMap { attribute(kAXValueAttribute, $0) as String? }.joined(separator: " "), action)
            }
        }
        return found != nil
    }
    guard let found else { return "no dialog" }
    press(found.button); pump(0.4)
    return found.texts
}
func newTerminalCopy(_ command: String) -> String {
    openList()
    guard let new = descendants(list!).first(where: { label($0) == "New" }) else { return "no + button" }
    _ = menu(new, choose: "Terminal Copy…")
    var number = 0
    until(4) { number = windows(twin).first { $0.layer == Int(CGWindowLevelForKey(.modalPanelWindow)) }?.number ?? 0; return number != 0 }
    pump(0.3); picture("terminal-dialog", number)
    return answerDialog("Make Copy", name: command)
}

func testTerminal() {
    let tool = "twintraytool", copy = "\(tool) 2", files = FileManager.default
    let folder = "\(home)/Library/Application Support/Twin Terminal Copies/\(tool)-2", link = "\(home)/.local/bin/\(tool)-2"
    until(10) { icon != nil }

    // 18
    check("the dialog opens in front", newTerminalCopy("nosuchtool") == "in front")
    let reason = closeDialog("OK")
    check("a command that does not exist gets a reason", reason.contains("nosuchtool"), reason)
    _ = newTerminalCopy(tool); openList()
    check("the dialog makes a copy", until(4) { value(copy) == "Not running" }, value(copy))
    check("the command is there", files.fileExists(atPath: link))
    if let window = windows(twin).first { picture("terminal-list", window.number) }
    let titles = moreMenu(copy)
    check("menu of a terminal copy", titles == ["Rename Copy…", "Show Data in Finder", "Delete Copy…"], "\(titles)")

    // 19
    clickRow(copy)
    var log: [String] = []
    until(8) { log = ((try? String(contentsOfFile: output + "/tool.log")) ?? "").split(separator: "|").map(String.init); return log.count == 3 }
    check("a click starts the tool in the terminal", log.count == 3, "\(log)")
    guard log.count == 3, let pid = pid_t(log[0]) else { return }
    check("it starts in the user's home folder", log[1] == home, log[1])  // macOS gives the terminal Twin's home, here the test's
    openList()
    check("the row shows that it runs", until(5) { value(copy) == "Running" }, value(copy))

    // 20
    _ = moreMenu(copy, choose: "Delete Copy…"); _ = closeDialog("Delete")
    let refusal = closeDialog("OK")
    check("an open copy is not deleted", refusal.contains("Close \(copy)") && files.fileExists(atPath: folder), refusal)
    _ = moreMenu(copy, choose: "Rename Copy…"); _ = answerDialog("Rename", name: "Work Tool"); openList()
    check("a rename keeps the command and the running state", until(4) { value("Work Tool") == "Running" } && files.fileExists(atPath: link), value("Work Tool"))
    kill(pid, SIGTERM)
    check("the row shows that it stopped", until(6) { value("Work Tool") == "Not running" }, value("Work Tool"))
    _ = moreMenu("Work Tool", choose: "Delete Copy…")
    let question = closeDialog("Delete")
    check("delete says what goes", question.contains("\(tool)-2"), question)
    openList()
    check("delete removes the row, the command and the folder",
          until(4) { row("Work Tool") == nil } && (try? files.attributesOfItem(atPath: link)) == nil && !files.fileExists(atPath: folder))
    key(53)
}

// MARK: The test

guard AXIsProcessTrusted() else { check("this terminal has the Accessibility permission", false, "allow it in System Settings"); finish() }
if part == "mouse" { testMouse(); finish() }
if part == "terminal" { testTerminal(); finish() }
DispatchQueue.global().asyncAfter(deadline: .now() + 110) { print("the test took more than 110 seconds"); exit(1) }

// 1
check("the icon is in the menu bar", until(10) { icon != nil }, icon.map { "\(frame($0))" } ?? "none")
guard icon != nil else { finish() }
check("no Dock icon", NSRunningApplication(processIdentifier: twin)?.activationPolicy == .accessory)
check("no window at the start", windows(twin).isEmpty, "\(windows(twin).count)")

// 2, 3, 11
let frontBefore = front()
openList()
let listWindow = windows(twin).first, iconFrame = frame(icon!)
check("the list is directly below the icon", listWindow.map { abs($0.frame.minY - iconFrame.maxY) < 12 && $0.frame.minX <= iconFrame.maxX && $0.frame.maxX >= iconFrame.minX } ?? false,
      "list \(listWindow?.frame ?? .zero), icon \(iconFrame)")
check("the list is compact", (listWindow?.frame.width ?? 999) <= 240, "\(listWindow?.frame.size ?? .zero)")
check("the app in front stays in front while the list is open", front() == frontBefore, "front \(front()), before \(frontBefore)")
let names = [fixture] + (2...9).map { "\(fixture) \($0)" } + ["ChatGPT · Account 1", "Web B"]
check("every app, copy and profile has a row, in order", rows().map(label) == names, "\(rows().map(label))")
if let listWindow { picture("list", listWindow.number) }
press(icon!)
check("a second click on the icon closes the list", until(2) { list == nil && windows(twin).isEmpty })
openList()
key(53)
check("Esc closes the list", until(2) { list == nil })
check("the app in front did not change", front() == frontBefore, "front \(front()), before \(frontBefore)")

// 4, 5, 10
let two = opensOnly("a click opens only that copy", "\(fixture) 2") { clickRow("\(fixture) 2") }
check("the list closes after a click", list == nil)
let normal = opensOnly("a click opens the normal app while a copy runs", fixture) { clickRow(fixture) }
_ = opensOnly("a click on a running copy starts nothing", "\(fixture) 2") { clickRow("\(fixture) 2") }
openList()
check("the list shows what runs", until(5) { value("\(fixture) 2") == "Running" && value(fixture) == "Running" && value("\(fixture) 3") == "Not running" },
      "2: \(value("\(fixture) 2")), 3: \(value("\(fixture) 3"))")
if let window = windows(twin).first { picture("list-running", window.number) }
if let more = row("\(fixture) 2").flatMap({ row in descendants(row).first { label($0) == "More" } }) {  // a picture with the menu open
    press(more, wait: false); pump(0.6)
    _ = windows(twin).enumerated().map { picture("menu-\($0.offset)", $0.element.number) }
    key(53); pump(0.3)
}

// 7
let copyActions = ["Rename Copy…", "Show Data in Finder", "Delete Copy…"]
let runningMenu = moreMenu("\(fixture) 2"), stoppedMenu = moreMenu("\(fixture) 3"), normalMenu = moreMenu(fixture), webMenu = moreMenu("Web B")
check("menu of a running copy", runningMenu == ["Quit"] + copyActions, "\(runningMenu)")
check("menu of a copy that does not run has no Quit", stoppedMenu == copyActions, "\(stoppedMenu)")
check("menu of the running normal app has only Quit", normalMenu == ["Quit"], "\(normalMenu)")
check("menu of a web profile", webMenu == ["Edit…", "Sign Out…", "Delete…"], "\(webMenu)")
openList()
let newMenu = descendants(list!).first { label($0) == "New" }.map { menu($0) } ?? []
check("the + menu", newMenu == ["Desktop Copy…", "Terminal Copy…", "Web Profile…"], "\(newMenu)")
openList()
let settingsMenu = descendants(list!).first { label($0) == "Settings" }.map { menu($0) } ?? []
check("the settings menu", settingsMenu == ["Open at Login", "Quit Twin"], "\(settingsMenu)")

// 6
let twoApp = AXUIElementCreateApplication(two)
if let window = (attribute(kAXWindowsAttribute, twoApp) as [AXUIElement]?)?.first, let close: AXUIElement = attribute(kAXCloseButtonAttribute, window) { press(close) }
check("the copy runs with no window", until(3) { windows(two).isEmpty })
NSRunningApplication(processIdentifier: normal)?.activate(options: [.activateIgnoringOtherApps]); pump(0.5)
clickRow("\(fixture) 2")
let isBack = until(5) { !windows(two).isEmpty }
check("a click shows a window again", isBack, isBack ? "" : "no window (macOS can wait for the question about Automation)")

// 7, 10: Quit in the menu stops only that copy
_ = moreMenu("\(fixture) 2", choose: "Quit")
check("Quit stops only that copy", until(5) { running()["\(fixture) 2"] == nil } && running()[fixture]?.count == 1, summary(running()))
openList()
check("the list shows that it stopped", until(5) { value("\(fixture) 2") == "Not running" }, value("\(fixture) 2"))
key(53); until(2) { list == nil }

// 13
NSRunningApplication(processIdentifier: normal)?.activate(options: [.activateIgnoringOtherApps]); until(3) { front() == normal }
_ = moreMenu("\(fixture) 4", choose: "Rename Copy…")
until(4) { front() == twin }
NSRunningApplication(processIdentifier: normal)?.activate(options: [.activateIgnoringOtherApps]); until(3) { front() == normal }
press(icon!)
check("a click on the icon brings an open dialog back", until(3) { front() == twin } && list == nil)
let renameDialog = answerDialog("Rename", name: "Renamed")
check("the rename dialog opens in front", renameDialog == "in front", renameDialog)
check("Twin gives the keyboard back after the dialog", until(3) { front() == normal }, "front \(front()), before \(normal)")
openList()
check("the dialog renames the copy", until(4) { row("Renamed") != nil && row("\(fixture) 4") == nil })
key(53); until(2) { list == nil }

// 8: the list is closed, so its information is old
let nine = opensOnly("⌃⌥9 opens the ninth app", "\(fixture) 9") { key(25, [.maskControl, .maskAlternate]) }
NSRunningApplication(processIdentifier: normal)?.activate(options: [.activateIgnoringOtherApps]); until(3) { front() == normal }
_ = opensOnly("⌃⌥9 again starts nothing", "\(fixture) 9") { key(25, [.maskControl, .maskAlternate]) }
kill(nine, SIGKILL); until(3) { running()["\(fixture) 9"] == nil }
_ = opensOnly("a click after the copy stopped opens it again", "\(fixture) 9") { clickRow("\(fixture) 9") }

// 10: a copy made, renamed and removed by another process while the list is open
let tool = "\(output)/Twin.app/Contents/MacOS/Twin"
openList()
_ = run(tool, ["--make-copy", "\(output)/\(fixture).app", "10"], home: home)
check("a new copy appears in the open list", until(6) { row("\(fixture) 10") != nil }, "\(rows().count) rows")
_ = run(tool, ["--rename-copy", "\(fixture) 10", "Work"], home: home)
check("a new name appears in the open list", until(6) { row("Work") != nil && row("\(fixture) 10") == nil })
try? FileManager.default.removeItem(atPath: "\(home)/Applications/Work.app")
check("a removed copy leaves the open list", until(6) { row("Work") == nil })

// 9
clickRow("Web B")
check("a web profile opens in its own window", until(5) { windows(twin).filter { $0.layer == 0 }.count == 1 } && list == nil)
check("Twin still has no Dock icon", NSRunningApplication(processIdentifier: twin)?.activationPolicy == .accessory)
func webWindow() -> AXUIElement? { (attribute(kAXWindowsAttribute, twinApp) as [AXUIElement]?)?.first { label($0).hasPrefix("Web ") } }
func windowTitles() -> [String] { ((attribute(kAXWindowsAttribute, twinApp) as [AXUIElement]?) ?? []).map(label) }
check("the window has the profile's name", until(3) { windowTitles().contains("Web B") }, "\(windowTitles())")
if let window = windows(twin).first(where: { $0.layer == 0 }) { picture("web", window.number) }
clickRow("Web B"); pump(0.7)
check("a second click opens no second window", windows(twin).filter { $0.layer == 0 }.count == 1)
_ = moreMenu("Web B", choose: "Edit…")
let editDialog = answerDialog("Save", name: "Web C")
check("a new name reaches the open window", until(3) { windowTitles().contains { $0.hasPrefix("Web C") } }, "\(editDialog), \(windowTitles())")
if let window = webWindow(), let close: AXUIElement = attribute(kAXCloseButtonAttribute, window) { press(close) }
check("the window closes and Twin stays in the menu bar", until(3) { windows(twin).isEmpty } && icon != nil)
check("Twin gives the keyboard back", until(3) { front() != twin }, "front \(front()), Twin \(twin)")

// 12
let before = running()
openList()
if let settings = descendants(list!).first(where: { label($0) == "Settings" }) { _ = menu(settings, choose: "Quit Twin") }
check("Quit Twin quits Twin", until(5) { NSRunningApplication(processIdentifier: twin) == nil })
pump(1)
check("the copies keep running", running() == before && !before.isEmpty, summary(running()))
finish()
