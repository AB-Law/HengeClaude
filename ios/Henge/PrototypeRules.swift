import Foundation
import WebKit

/// What a prototype's page may load: files of its own folder, and nothing from the network. No UIKit, so a Mac can
/// check it against a real web view.
enum PrototypeRules {
    /// Everything it asks for is blocked (pictures, styles, scripts, fetch, sockets) but files and what a page makes itself.
    static let blockList = """
    [{"trigger":{"url-filter":".*"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^file:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}},
     {"trigger":{"url-filter":"^blob:"},"action":{"type":"ignore-previous-rules"}}]
    """

    /// Where the view itself may go: a file inside folder, with links followed.
    static func allows(_ url: URL, in folder: URL) -> Bool {
        // Both spelled the same way: on a phone /var is a link to /private/var, and either may come in.
        func plain(_ u: URL) -> String { u.standardizedFileURL.resolvingSymlinksInPath().path }
        return url.isFileURL && plain(url).hasPrefix(plain(folder) + "/")
    }

    /// A web view's setup: nothing kept, and no WebRTC, which the block list does not cover.
    @MainActor static func configuration() -> WKWebViewConfiguration {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.userContentController.addUserScript(WKUserScript(source: "delete window.RTCPeerConnection; delete window.webkitRTCPeerConnection;",
                                                           injectionTime: .atDocumentStart, forMainFrameOnly: false))
        return c
    }

    /// Puts the block list on the view; false: it could not be made, and nothing is to be loaded then.
    @MainActor static func block(_ view: WKWebView, then: @escaping @MainActor (Bool) -> Void) {
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "henge.prototype", encodedContentRuleList: blockList) { list, error in
            MainActor.assumeIsolated {
                if let list { view.configuration.userContentController.add(list) }
                else { NSLog("prototype: the block list was refused: %@", error?.localizedDescription ?? "?") }
                then(list != nil)
            }
        }
    }
}
