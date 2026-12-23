#if DEBUG
import UIKit

/// TEMPORARY diagnosis for #849; removed before review. Records, for every
/// touch the app receives, which gesture recognizers hold it and which of
/// them recognized, so a lost tap names the recognizer that took it.
@MainActor
enum TouchTrace849 {
    private static var held: [ObjectIdentifier: [UIGestureRecognizer]] = [:]
    private static let handle: FileHandle? = {
        let path = "/tmp/diag849.log"
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        let h = FileHandle(forWritingAtPath: path)
        _ = try? h?.seekToEnd()
        return h
    }()

    static func write(_ line: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        f.timeZone = TimeZone(identifier: "UTC")
        let text = "D849 \(f.string(from: Date())) pid=\(getpid()) \(line)\n"
        try? handle?.write(contentsOf: Data(text.utf8))
    }

    static func stack(_ name: String) {
        write("STACK \(name)")
        for frame in Thread.callStackSymbols.dropFirst(2).prefix(26) {
            write("  | \(frame.split(separator: " ", omittingEmptySubsequences: true).dropFirst().joined(separator: " "))")
        }
    }

    static func install() {
        guard let a = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
              let b = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.d849_sendEvent(_:)))
        else { return }
        method_exchangeImplementations(a, b)
        write("INSTALL os=\(UIDevice.current.systemVersion) model=\(UIDevice.current.name)")
    }

    private static func describe(_ g: UIGestureRecognizer) -> String {
        var depth = 0
        var v = g.view
        while let next = v?.superview { depth += 1; v = next }
        return "\(type(of: g)) name=\(g.name ?? "-") state=\(g.state.rawValue) cancels=\(g.cancelsTouchesInView) delaysB=\(g.delaysTouchesBegan) delaysE=\(g.delaysTouchesEnded) on=\(g.view.map { String(describing: type(of: $0)) } ?? "nil") viewDepth=\(depth) enabled=\(g.isEnabled)"
    }

    static func before(_ event: UIEvent) {
        for touch in event.allTouches ?? [] {
            let id = ObjectIdentifier(touch)
            let p = touch.location(in: nil)
            write("EVENT phase=\(touch.phase.rawValue) t=\(touch.timestamp) up=\(ProcessInfo.processInfo.systemUptime) at=(\(Int(p.x)),\(Int(p.y))) view=\(touch.view.map { String(describing: type(of: $0)) } ?? "nil") window=\(touch.window.map { String(describing: type(of: $0)) } ?? "nil")")
            if touch.phase == .began { held[id] = nil }
        }
    }

    static func after(_ event: UIEvent) {
        for touch in event.allTouches ?? [] {
            let id = ObjectIdentifier(touch)
            let phase = touch.phase
            if phase == .began {
                let all = touch.gestureRecognizers ?? []
                held[id] = all
                write(" HELD view=\(touch.view.map { String(describing: type(of: $0)) } ?? "nil") count=\(all.count)")
                for g in all { write("  G \(describe(g))") }
                var v: UIView? = touch.view
                var chain: [String] = []
                while let c = v { chain.append(String(describing: type(of: c)).prefix(60).description); v = c.superview }
                for (i, c) in chain.enumerated() { write("  V \(i) \(c)") }
            } else if phase != .stationary {
                report(" AFTER phase=\(phase.rawValue)", held[id] ?? [])
                if phase == .ended || phase == .cancelled {
                    let list = held[id] ?? []
                    held[id] = nil
                    DispatchQueue.main.async { report(" NEXT", list) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { report(" LATER", list) }
                }
            }
        }
    }

    private static func report(_ tag: String, _ list: [UIGestureRecognizer]) {
        let active = list.filter { $0.state != .possible && $0.state != .failed }
        write("\(tag) active=\(active.count) failed=\(list.filter { $0.state == .failed }.count)")
        for g in active { write("  * \(describe(g))") }
    }
}

extension UIApplication {
    @objc func d849_sendEvent(_ event: UIEvent) {
        let touches = event.type == .touches
        if touches { TouchTrace849.before(event) }
        d849_sendEvent(event)
        if touches { TouchTrace849.after(event) }
    }
}
#endif
