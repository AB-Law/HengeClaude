import SwiftUI

/// The last tool runs that ended in a crash, a trap or an exception, as henge.log says it (tl_tool.h keeps 20).
enum Failures {
    static func recent() -> (count: Int, text: String) {
        var text = [CChar](repeating: 0, count: 32768)
        let n = henge_tl_tool_failures(&text, text.count)
        return (Int(n), String(cString: text))
    }
}

/// "Recent failures", with Copy to paste into Claude.
struct FailuresList: View {
    @State private var text = ""

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Nothing has crashed since Foundry was opened." : text)
                .font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .navigationTitle("Recent failures")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Copy") { TerminalSession.shared.copy(text) }.disabled(text.isEmpty) } }
        .onAppear { text = Failures.recent().text }
    }
}

/// The same as a sheet of its own, from the gauge's warning.
struct FailuresSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FailuresList().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}
