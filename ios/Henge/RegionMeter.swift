import SwiftUI

/// What is left before a tool ends in 127 (the region programs are loaded into, given back only by a restart) or iOS
/// closes Foundry (memory).
struct RegionNumbers: Equatable {
    var used = 0, size = 0, memory = 0
    static var now: RegionNumbers {
        RegionNumbers(used: Int(henge_tl_region_used()), size: Int(henge_tl_region_size()), memory: Int(henge_available_memory()))
    }
    /// Amber: over 85% of the region is taken.
    var nearlyFull: Bool { size > 0 && Double(used) > 0.85 * Double(size) }
    var line: String {
        let left = memory >= 1 << 30 ? String(format: "%.1f GB", Double(memory) / Double(1 << 30)) : "\(memory >> 20) MB"
        return "Code \(used >> 20)/\(size >> 20) MB · Memory \(left) left"
    }

    /// The loaded tools, largest first, and what else is in the region (the terminal's program, built programs).
    static func tools() -> [(name: String, bytes: Int)] {
        var text = [CChar](repeating: 0, count: 16384)
        _ = henge_tl_tool_list(&text, text.count)
        var all = String(cString: text).split(separator: "\n").compactMap { line -> (String, Int)? in
            let p = line.split(separator: "\t")
            return p.count == 2 ? Int(p[1]).map { (String(p[0]), $0) } : nil
        }
        all.sort { $0.1 > $1.1 }
        let rest = Int(henge_tl_region_used()) - all.reduce(0) { $0 + $1.1 }
        if rest > 0 { all.append(("Everything else", rest)) }
        return all
    }
}

/// A thin gauge under the terminal's title bar; a tap lists what is loaded.
struct RegionBar: View {
    @State private var numbers = RegionNumbers()
    @State private var failures = 0
    @State private var open = false
    @State private var showFailures = false

    private var color: Color { numbers.nearlyFull ? Color(red: 1, green: 0.74, blue: 0.18) : Color(white: 0.55) }

    var body: some View {
        VStack(spacing: 0) {
            if numbers.size > 0 {
              HStack(spacing: 0) {
                Button { open = true } label: {
                    VStack(spacing: 3) {
                        Text(numbers.line).font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(color)
                            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10)
                        GeometryReader { g in
                            Rectangle().fill(color).frame(width: g.size.width * min(1, Double(numbers.used) / Double(numbers.size)))
                        }
                        .frame(height: 2).background(Color(white: 0.18))
                    }
                    .padding(.top, 4).background(Color(white: 0.08)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(numbers.line)
                if failures > 0 {
                    Button { showFailures = true } label: {
                        Label("\(failures)", systemImage: "exclamationmark.triangle")
                            .font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(Color(red: 1, green: 0.48, blue: 0.44))
                            .padding(.horizontal, 10).frame(height: 20).background(Color(white: 0.08)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Recent failures: \(failures)")
                }
              }
            }
        }
        // While the terminal is on screen.
        .task {
            while !Task.isCancelled {
                numbers = .now
                failures = Failures.recent().count
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
        .sheet(isPresented: $open) { RegionSheet() }
        .background(Color.clear.sheet(isPresented: $showFailures) { FailuresSheet() }) // one sheet to a view
    }
}

struct RegionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var numbers = RegionNumbers.now
    @State private var tools: [(name: String, bytes: Int)] = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(numbers.line).font(.system(size: 14, design: .monospaced))
                } footer: {
                    Text("Code room is only given back when Foundry is quit and opened again.")
                }
                Section {
                    NavigationLink("Recent failures") { FailuresList() }
                }
                Section("Loaded") {
                    ForEach(Array(tools.enumerated()), id: \.offset) { _, t in
                        HStack {
                            Text(t.name)
                            Spacer()
                            Text("\(t.bytes >> 20) MB").foregroundStyle(.secondary)
                        }
                        .font(.system(size: 14, design: .monospaced))
                    }
                }
            }
            .navigationTitle("Room left")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            // Off the main thread: the list waits for the loader while it is loading something.
            tools = await Task.detached { RegionNumbers.tools() }.value
            numbers = .now
        }
    }
}
