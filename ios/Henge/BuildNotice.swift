import UIKit
import UserNotifications

/// A notification when a build or a long tool run ends while Foundry is in the background (it stays awake for them,
/// KeepAlive). The build and the other tools say so themselves (ToolHooks); what the terminal's program starts on its
/// own, such as a make from Claude's shell, is seen from the loader.
@MainActor
enum BuildNotice {
    nonisolated static let prefix = "henge.build."
    private static var jobs = 0
    private static var askedYet = false
    private static var lastBuild = -Double.infinity
    /// The stretch of tool runs going on: since when, last seen, and whether someone else reports it.
    private static var since: Double?
    private static var seen = 0.0
    private static var covered = false
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// Asks for permission the first time there is something to tell about, while the question can be shown.
    private static func ask() {
        guard !askedYet, UIApplication.shared.applicationState == .active else { return }
        askedYet = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            HengeLog.log("notice", "notifications \(granted ? "allowed" : "not allowed")")
        }
    }

    static func began(_ tool: String) {
        jobs += 1
        if tool == "build" { ask() }
    }

    static func ended(_ job: ToolJob) {
        jobs = max(jobs - 1, 0)
        guard ProgramRunner.away, let n = job.notice else { return }
        // A command that ran a build (xcodebuild) has been reported by the build.
        if job.tool == "build" { lastBuild = now } else if lastBuild > now - job.seconds { return }
        post(n.title, n.body)
    }

    /// Every 2 s (KeepAlive's timer).
    static func tick() {
        if henge_tl_tool_running() != 0 {
            if since == nil { since = now; covered = false }
            seen = now
            // A tool's own runs are reported by it; a built program's end is not news.
            if jobs > 0 || ProgramRunner.active { covered = true }
            if now - (since ?? now) > 30 { ask() } // a long run: worth telling about
        } else if let start = since, now - seen >= 4 { // a short gap is between two runs
            since = nil
            if !covered && seen - start > 30 && ProgramRunner.away {
                let s = seen - start
                post("Tool run finished", "It took \(s < 90 ? "\(Int(s)) s" : "\(Int((s / 60).rounded())) min").")
            }
        }
    }

    private static func post(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: prefix + UUID().uuidString, content: content, trigger: nil)) { error in
            HengeLog.log("notice", error.map { "not posted (\(title)): \($0.localizedDescription)" } ?? "posted: \(title)")
        }
    }
}
