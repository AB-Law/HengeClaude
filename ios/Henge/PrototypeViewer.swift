import SwiftUI
import UIKit
import WebKit

/// A project's prototype page and the web view that shows it (PrototypeRules says what it may load).
@MainActor
final class PrototypePage: NSObject, ObservableObject, WKNavigationDelegate {
    let project: URL
    private let folder: URL, first: URL
    let web: WKWebView
    @Published var problem = ""
    private var blocked = false

    init(project: URL, folder: URL, first: URL) {
        self.project = project
        self.folder = folder
        self.first = first
        web = WKWebView(frame: .zero, configuration: PrototypeRules.configuration())
        super.init()
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never // the page sees the safe area itself (env())
        load()
    }

    private func load() {
        PrototypeRules.block(web) { [self] ok in
            guard ok else { problem = "Not shown: the network could not be blocked for it."; return }
            blocked = true
            web.loadFileURL(first, allowingReadAccessTo: folder)
        }
    }

    /// The page on screen again, as the files are now.
    func reload() {
        guard blocked else { load(); return }
        problem = ""
        if let u = web.url, FileManager.default.fileExists(atPath: u.path) { web.reloadFromOrigin() }
        else { web.loadFileURL(first, allowingReadAccessTo: folder) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let u = action.request.url, PrototypeRules.allows(u, in: folder) else {
            HengeLog.log("macapps", "prototype: not opened: it is outside the prototype's folder")
            decisionHandler(.cancel)
            return
        }
        if action.targetFrame == nil { // a link for a new window: there is only this one
            decisionHandler(.cancel)
            webView.loadFileURL(u, allowingReadAccessTo: folder)
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != 102 { problem = "The page could not be loaded: \(error.localizedDescription)" } // 102: refused above
    }
}

private struct PrototypeWeb: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// The prototype full screen under a small bar.
struct PrototypeViewer: View {
    @ObservedObject var page: PrototypePage
    let close: (_ approved: Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Button("Close") { close(false) }
                Spacer(minLength: 0)
                Button { page.reload() } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Reload")
                Button("Looks good") { close(true) }.fontWeight(.semibold).disabled(!TerminalSession.shared.running)
            }
            .font(.system(size: 16))
            .padding(.horizontal, 16).frame(height: 44)
            Divider()
            if !page.problem.isEmpty { Text(page.problem).font(.system(size: 14)).foregroundStyle(.red).padding(12) }
            PrototypeWeb(web: page.web).ignoresSafeArea(.container, edges: .bottom)
        }
        .background(Color(uiColor: .systemBackground))
    }

    @MainActor private static weak var shown: UIViewController?
    @MainActor private static weak var shownPage: PrototypePage?

    /// Opens the project's prototype over whatever is on screen, or reloads it when it is there. Nil: done; else why not.
    @MainActor static func show(_ project: URL) -> String? {
        guard let p = ProjectTools.prototype(of: project) else { return "\(project.lastPathComponent) has no prototype/index.html." }
        let (top, why) = ToolSheets.top()
        guard let top else { return why }
        if let old = shown, old.presentingViewController != nil {
            if shownPage?.project.path == project.path { shownPage?.reload(); return nil }
            guard let under = old.presentingViewController, top === old else { return "Another prototype is open: ask the user to close it." }
            old.dismiss(animated: false) { present(project, p, over: under) }
            return nil
        }
        present(project, p, over: top)
        return nil
    }

    @MainActor private static func present(_ project: URL, _ p: (folder: URL, page: URL), over top: UIViewController) {
        let page = PrototypePage(project: project, folder: p.folder, first: p.page)
        let name = project.lastPathComponent
        weak var host: UIViewController?
        let view = PrototypeViewer(page: page) { approved in
            host?.dismiss(animated: true) {
                guard approved else { return }
                // Typed, not sent: the person reads it and presses return, as with screenshots.
                TerminalSession.shared.paste("The prototype of \(name) is approved: build it. ")
                TerminalSession.shared.note("Press return to tell Claude")
                TerminalOpener.shared.open()
            }
        }
        let c = UIHostingController(rootView: view)
        c.modalPresentationStyle = .fullScreen
        // The phone's own light or dark, also over the terminal, which is always dark.
        c.overrideUserInterfaceStyle = top.view.window?.windowScene?.screen.traitCollection.userInterfaceStyle ?? .unspecified
        host = c
        shown = c
        shownPage = page
        top.present(c, animated: true)
        HengeLog.log("macapps", "prototype of \(name) shown")
    }
}

/// On the Claude tab, while a project has a prototype.
struct PrototypeCard: View {
    @State private var projects: [URL] = []
    @State private var problem = ""

    var body: some View {
        VStack(spacing: 0) {
            ForEach(projects, id: \.path) { p in
                Button {
                    problem = PrototypeViewer.show(p) ?? ""
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "rectangle.on.rectangle").foregroundStyle(Desk.accentLight)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Prototype").font(.system(size: 15, weight: .medium)).foregroundStyle(Desk.text)
                            Text(p.lastPathComponent).font(.system(size: 13)).foregroundStyle(Desk.dim).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Desk.faint)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !problem.isEmpty { Text(problem).font(.system(size: 13)).foregroundStyle(Desk.warn).padding(12) }
        }
        .modifier(CardWhen(shown: !projects.isEmpty))
        .task {
            while !Task.isCancelled {
                projects = ProjectTools.prototypes(in: TerminalSession.projects)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private struct CardWhen: ViewModifier {
        let shown: Bool
        func body(content: Content) -> some View {
            if shown { content.deskCard(radius: 16).padding(.bottom, 16) } else { content }
        }
    }
}
