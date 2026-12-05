import ApplicationServices
import EventKit
import Foundation
import ServiceManagement

/// `NotchHub --selftest-reminders <out.txt>`: round-trips a throwaway reminder through
/// the same EventKitService calls the Tugas UI uses (add → complete → uncomplete →
/// rename → delete), checking each step with a separate EKEventStore, then exits.
/// Launch it through `open` so it runs under NotchHub's own Reminders permission.
enum SelfTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        // `--status <out.txt>`: permission and login-item state as the app sees it.
        if let i = args.firstIndex(of: "--status"), i + 1 < args.count {
            let lines = [
                "accessibility=\(AXIsProcessTrusted())",
                "calendar=\(EKEventStore.authorizationStatus(for: .event).rawValue)",
                "reminders=\(EKEventStore.authorizationStatus(for: .reminder).rawValue)",
                "loginItem=\(SMAppService.mainApp.status.rawValue)",
            ]
            try? lines.joined(separator: "\n").write(toFile: args[i + 1], atomically: true, encoding: .utf8)
            exit(0)
        }
        guard let i = args.firstIndex(of: "--selftest-reminders"), i + 1 < args.count else { return }
        let out = URL(fileURLWithPath: args[i + 1])
        var log: [String] = []
        func check(_ name: String, _ ok: Bool) { log.append("\(ok ? "PASS" : "FAIL") \(name)") }

        let status = EKEventStore.authorizationStatus(for: .reminder)
        log.append("auth=\(status.rawValue)")
        let ek = EventKitService.shared
        if ek.hasReminders {
            let verify = EKEventStore()
            func reread(_ id: String) -> EKReminder? {
                verify.reset()
                return verify.calendarItem(withIdentifier: id) as? EKReminder
            }
            let title = "NotchHub selftest \(UUID().uuidString.prefix(6))"
            if let r = ek.addReminder(title, list: nil, dueToday: true) {
                let id = r.calendarItemIdentifier
                check("add", reread(id)?.title == title)
                check("complete", ek.setCompleted(r, true) && reread(id)?.isCompleted == true)
                check("uncomplete", ek.setCompleted(r, false) && reread(id)?.isCompleted == false)
                check("rename", ek.rename(r, to: title + " renamed") && reread(id)?.title == title + " renamed")
                check("delete", ek.delete(r) && reread(id) == nil)
            } else {
                check("add", false)
            }
        } else {
            log.append("FAIL no Reminders access")
        }
        try? log.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
        exit(0)
    }
}
