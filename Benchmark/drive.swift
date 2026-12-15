// Leaf Metal vs Sublime Text power benchmark driver.
// Build: swiftc -O drive.swift -o drive -framework IOKit
// Writes boundaries.csv (per-process rusage at each phase boundary) and battery.csv (1 Hz).
import Cocoa
import IOKit

setvbuf(stdout, nil, _IOLBF, 0)
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let quick = CommandLine.arguments.contains("--quick")
let idleS = quick ? 3.0 : 40, typeS = quick ? 3.0 : 40, scrollS = quick ? 3.0 : 30, settleS = quick ? 2.0 : 8, baseS = quick ? 3.0 : 45
let frame = CGRect(x: 196, y: 73, width: 1120, height: 792)

var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb)
func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_REALTIME)) * 1e-9 }

func pids(matching test: (String) -> Bool) -> [(Int32, String)] {
    var buf = [Int32](repeating: 0, count: 8192)
    let n = Int(proc_listallpids(&buf, Int32(buf.count * 4)))
    var r: [(Int32, String)] = []
    for p in buf.prefix(n) where p > 0 {
        var name = [CChar](repeating: 0, count: 1024)
        if proc_name(p, &name, 1024) > 0 { let s = String(cString: name); if test(s) { r.append((p, s)) } }
    }
    return r
}
func pidOf(_ exact: String) -> Int32? { pids { $0 == exact }.first?.0 }

let watched = pids { $0 == "Leaf Metal" || $0 == "sublime_text" || $0.hasPrefix("plugin_host") || $0 == "WindowServer" }
guard let leaf = pidOf("Leaf Metal"), let subl = pidOf("sublime_text") else { print("both apps must be running"); exit(1) }

let bfile = FileHandle(forWritingAtPath: { let p = "\(outDir)/boundaries.csv"; FileManager.default.createFile(atPath: p, contents: nil); return p }())!
bfile.write("epoch,label,pid,proc,energy_nj,cpu_ns,intr_wakeups,idle_wakeups,writes,footprint\n".data(using: .utf8)!)
func mark(_ label: String) {
    let t = now()
    var s = ""
    for (p, name) in watched {
        var r = rusage_info_v6()
        let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V6, $0) } }
        if ok == 0 {
            let cpu = (r.ri_user_time + r.ri_system_time) * UInt64(tb.numer) / UInt64(tb.denom)
            s += String(format: "%.3f,%@,%d,%@,%llu,%llu,%llu,%llu,%llu,%llu\n", t, label, p, name, r.ri_energy_nj, cpu, r.ri_interrupt_wkups, r.ri_pkg_idle_wkups, r.ri_logical_writes, r.ri_phys_footprint)
        }
    }
    bfile.write(s.data(using: .utf8)!)
    print(String(format: "%.0f  %@", t, label))
}

// Battery sampler, 1 Hz
let battPath = "\(outDir)/battery.csv"
FileManager.default.createFile(atPath: battPath, contents: "epoch,voltage_mV,instant_mA,battery_power_mW,system_load_mW,percent\n".data(using: .utf8))
let bh = FileHandle(forWritingAtPath: battPath)!; bh.seekToEndOfFile()
Thread.detachNewThread {
    let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    func num(_ k: String) -> Int { (IORegistryEntryCreateCFProperty(svc, k as CFString, nil, 0)?.takeRetainedValue() as? NSNumber)?.intValue ?? 0 }
    while true {
        let tel = IORegistryEntryCreateCFProperty(svc, "PowerTelemetryData" as CFString, nil, 0)?.takeRetainedValue() as? [String: Any] ?? [:]
        let bp = (tel["BatteryPower"] as? NSNumber)?.intValue ?? 0, sl = (tel["SystemLoad"] as? NSNumber)?.intValue ?? 0
        let line = String(format: "%.3f,%d,%d,%d,%d,%d\n", now(), num("Voltage"), Int(Int16(truncatingIfNeeded: num("InstantAmperage"))), bp, sl, num("CurrentCapacity"))
        bh.write(line.data(using: .utf8)!)
        Thread.sleep(forTimeInterval: 1)
    }
}

func focusedPid() -> Int32 {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedApplicationAttribute as CFString, &v) == .success else { return -1 }
    var p: Int32 = -1; AXUIElementGetPid(v as! AXUIElement, &p); return p
}
func guardFocus(_ pid: Int32) {
    if focusedPid() != pid { mark("ABORT"); print("ABORT: focus left the target app (focused pid \(focusedPid()))"); exit(2) }
}
func activate(_ pid: Int32) {
    NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateAllWindows])
    for _ in 0..<50 { if focusedPid() == pid { break }; Thread.sleep(forTimeInterval: 0.1) }
}
func placeWindow(_ pid: Int32) {
    let app = AXUIElementCreateApplication(pid)
    var w: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXMainWindowAttribute as CFString, &w) == .success else { print("no main window for \(pid)"); return }
    var pos = frame.origin, size = frame.size
    AXUIElementSetAttributeValue(w as! AXUIElement, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pos)!)
    AXUIElementSetAttributeValue(w as! AXUIElement, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
    AXUIElementPerformAction(w as! AXUIElement, kAXRaiseAction as CFString)
}
let src = CGEventSource(stateID: .hidSystemState)
func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], text: String? = nil) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = flags
        if let t = text { let u = Array(t.utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u) }
        e.post(tap: .cghidEventTap)
        usleep(8000)
    }
}
func sleepUntil(_ t: Double) { let d = t - now(); if d > 0 { Thread.sleep(forTimeInterval: d) } }

let prose = "The trail turns east at the second bend and the river runs quiet under the old bridge. "
let letterCodes: [Character: CGKeyCode] = ["a":0,"s":1,"d":2,"f":3,"h":4,"g":5,"z":6,"x":7,"c":8,"v":9,"b":11,"q":12,"w":13,"e":14,"r":15,"y":16,"t":17,"o":31,"u":32,"i":34,"p":35,"l":37,"j":38,"k":40,"n":45,"m":46,".":47," ":49,"T":17]

func round(_ name: String, _ pid: Int32, _ n: Int) {
    let tag = "\(name)#\(n)"
    activate(pid); placeWindow(pid); Thread.sleep(forTimeInterval: 0.5)
    guardFocus(pid)
    key(126, .maskCommand)            // caret to document start, same spot in both apps
    Thread.sleep(forTimeInterval: settleS)
    mark("\(tag):idle:start"); Thread.sleep(forTimeInterval: idleS); guardFocus(pid); mark("\(tag):idle:end")

    mark("\(tag):type:start")
    let t0 = now(); var i = 0
    while now() - t0 < typeS {
        guardFocus(pid)
        let ch = Array(prose)[i % prose.count]
        if i > 0 && i % prose.count == 0 { key(36) }   // Return after each sentence
        key(letterCodes[ch] ?? 49, ch == "T" ? .maskShift : [], text: String(ch))
        i += 1
        sleepUntil(t0 + Double(i) / 8.0)               // 8 chars/s
    }
    mark("\(tag):type:end")

    // scroll: cursor to window centre, 60 events/s, direction flips every 3 s
    let c = CGPoint(x: frame.midX, y: frame.midY)
    CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: c, mouseButton: .left)!.post(tap: .cghidEventTap)
    Thread.sleep(forTimeInterval: 0.3)
    mark("\(tag):scroll:start")
    let s0 = now(); var k = 0
    while now() - s0 < scrollS {
        if k % 60 == 0 { guardFocus(pid) }
        let dir: Int32 = (Int((now() - s0) / 3) % 2 == 0) ? -12 : 12
        CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: dir, wheel2: 0, wheel3: 0)!.post(tap: .cghidEventTap)
        k += 1; sleepUntil(s0 + Double(k) / 60.0)
    }
    mark("\(tag):scroll:end")
}

func baseline(_ label: String) {
    let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first!
    activate(finder.processIdentifier)
    NSRunningApplication(processIdentifier: leaf)?.hide(); NSRunningApplication(processIdentifier: subl)?.hide()
    Thread.sleep(forTimeInterval: settleS)
    mark("\(label):start"); Thread.sleep(forTimeInterval: baseS); mark("\(label):end")
    NSRunningApplication(processIdentifier: leaf)?.unhide(); NSRunningApplication(processIdentifier: subl)?.unhide()
}

print("watching:", watched)
baseline("base#1")
round("leaf", leaf, 1)
round("subl", subl, 1)
round("subl", subl, 2)
round("leaf", leaf, 2)
baseline("base#2")
mark("DONE")
Thread.sleep(forTimeInterval: 1.5)
