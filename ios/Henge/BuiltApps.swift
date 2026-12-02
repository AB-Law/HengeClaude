import SwiftUI
import UIKit

/// The IPA the last good build made, kept for the "Open in…" buttons, also after a restart. Foundry never signs or
/// installs it: the share sheet hands the file to whatever the person picks, such as their signing app.
@MainActor
final class LastBuild: ObservableObject {
    static let shared = LastBuild()
    private static let key = "henge.lastIPA"
    @Published private(set) var ipa: URL?
    /// Built in this launch and not yet put away: the terminal shows its bar.
    @Published var fresh = false

    private init() {
        // Kept relative to Projects: the app's folder changes with each install.
        guard let name = UserDefaults.standard.string(forKey: Self.key) else { return }
        let u = TerminalSession.projects.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: u.path) { ipa = u }
    }

    func note(_ u: URL) {
        let base = TerminalSession.projects.resolvingSymlinksInPath().path + "/", path = u.resolvingSymlinksInPath().path
        if path.hasPrefix(base) { UserDefaults.standard.set(String(path.dropFirst(base.count)), forKey: Self.key) }
        ipa = u
        fresh = true
    }

    /// Forgets one that was deleted since.
    func check() {
        if let u = ipa, !FileManager.default.fileExists(atPath: u.path) { ipa = nil; fresh = false }
    }
}

/// What a tool puts on the screen, over whatever is there (the terminal is a full-screen cover).
@MainActor
enum ToolSheets {
    /// The screen to present on; or why there is none.
    static func top() -> (UIViewController?, String) {
        guard UIApplication.shared.applicationState == .active else { return (nil, "Foundry is not on screen: ask the user to open it, then try again.") }
        guard let top = DocPicker.topViewController() else { return (nil, "Foundry has no window to show it in.") }
        return (top, "")
    }

    static func share(_ url: URL) -> String? {
        let (top, why) = top()
        guard let top else { return why }
        if top is UIActivityViewController { return "A share sheet is open already." }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // An iPad shows it as a popover, which needs a place to point from.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
        HengeLog.log("macapps", "share sheet shown for \(url.lastPathComponent)")
        return nil
    }

    /// For a tool's thread: runs on the main thread and waits for the answer.
    nonisolated static func onMain<T: Sendable>(_ body: @MainActor () -> T) -> T {
        if Thread.isMainThread { return MainActor.assumeIsolated { body() } }
        return DispatchQueue.main.sync { MainActor.assumeIsolated { body() } }
    }
}

extension ToolHooks {
    /// The app's own: the terminal and the Dev tab share them.
    static var app: ToolHooks {
        ToolHooks(
            built: { ipa in DispatchQueue.main.async { LastBuild.shared.note(ipa) } },
            share: { ipa in ToolSheets.onMain { ToolSheets.share(ipa) } },
            prototype: { project in ToolSheets.onMain { PrototypeViewer.show(project) } },
            began: { tool in DispatchQueue.main.async { BuildNotice.began(tool) } },
            ended: { job in DispatchQueue.main.async { BuildNotice.ended(job) } })
    }
}

/// Asks for the terminal to come to the front: the Claude tab opens it.
@MainActor
final class TerminalOpener: ObservableObject {
    static let shared = TerminalOpener()
    @Published var asked = false
    /// Only a terminal that runs and is not on screen already.
    func open() {
        guard TerminalSession.shared.started, TerminalSession.shared.view?.window == nil else { return }
        asked = true
    }
}

/// In the terminal, under the title bar, after a good build.
struct BuiltBar: View {
    @ObservedObject private var last = LastBuild.shared
    @State private var share: ShareFile?

    var body: some View {
        if last.fresh, let ipa = last.ipa {
            HStack(spacing: 10) {
                Text("Built \(ipa.lastPathComponent)").lineLimit(1).truncationMode(.middle).foregroundStyle(Color(white: 0.82))
                Spacer(minLength: 0)
                Button("Open in…") { last.check(); if last.ipa != nil { share = ShareFile(url: ipa) } }
                    .foregroundStyle(Color(uiColor: TerminalLook.accent))
                Button { last.fresh = false } label: { Image(systemName: "xmark").frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .foregroundStyle(Color(white: 0.6)).accessibilityLabel("Put away")
            }
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .buttonStyle(.plain)
            .padding(.horizontal, 10).padding(.vertical, 2)
            .background(Color(white: 0.12))
            .sheet(item: $share) { ShareSheet(items: [$0.url]) }
        }
    }
}

/// On the Claude tab, while the last IPA is there.
struct BuiltCard: View {
    @ObservedObject private var last = LastBuild.shared
    @State private var share: ShareFile?

    var body: some View {
        Group {
            if let ipa = last.ipa {
                HStack(spacing: 12) {
                    Image(systemName: "shippingbox").foregroundStyle(Desk.accentLight)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ipa.lastPathComponent).font(.system(size: 15, weight: .medium)).foregroundStyle(Desk.text).lineLimit(1).truncationMode(.middle)
                        Text("Unsigned, from the last build").font(.system(size: 13)).foregroundStyle(Desk.dim)
                    }
                    Spacer(minLength: 0)
                    Button("Open in…") { last.check(); if last.ipa != nil { share = ShareFile(url: ipa) } }
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Desk.accentLight)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .deskCard(radius: 16)
                .padding(.bottom, 16)
                .sheet(item: $share) { ShareSheet(items: [$0.url]) }
            }
        }
        .onAppear { last.check() }
    }
}
