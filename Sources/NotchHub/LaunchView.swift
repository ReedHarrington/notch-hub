import AppKit
import NotchCore
import SwiftUI

/// The things on the Launch page, in the user's order.
@MainActor
@Observable
final class Launcher {
    private(set) var items: [LaunchItem]
    var problem: String?
    @ObservationIgnored private let isSaved: Bool
    static let most = 12

    init(items: [LaunchItem]? = nil) {
        isSaved = items == nil
        self.items = items ?? (UserDefaults.standard.stringArray(forKey: "launch") ?? []).compactMap { LaunchItem($0) }
    }

    func add(_ item: LaunchItem) {
        guard !items.contains(item) else { return }
        guard items.count < Self.most else { problem = "It is full. Remove one first."; return }
        problem = nil
        items.append(item)
        save()
    }

    func addCopied() {
        guard let item = LaunchItem(NSPasteboard.general.string(forType: .string) ?? "") else { problem = "Copy a link first."; return }
        add(item)
    }

    func remove(_ item: LaunchItem) { problem = nil; items.removeAll { $0 == item }; save() }

    func moveFirst(_ item: LaunchItem) {
        guard let index = items.firstIndex(of: item) else { return }
        items.insert(items.remove(at: index), at: 0)
        save()
    }

    private func save() { if isSaved { UserDefaults.standard.set(items.map(\.id), forKey: "launch") } }
}

/// Favorite apps, folders and websites, and how hard the Mac works.
struct LaunchView: View {
    let hub: Hub

    var body: some View {
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Quick launch").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if let problem = hub.launcher.problem { Text(problem).font(.system(size: 10)).foregroundStyle(.orange) }
                    Menu {
                        Button("Add an app…") { choose(in: URL(fileURLWithPath: "/Applications")) }
                        Button("Add a folder or file…") { choose(in: .homeDirectory) }
                        Button("Add the copied link") { hub.launcher.addCopied() }
                    } label: { Image(systemName: "plus").font(.system(size: 11, weight: .bold)).frame(width: 24, height: 20).contentShape(.rect) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("Add to quick launch")
                }
                .frame(height: 20)
                if hub.launcher.items.isEmpty {
                    Text("Press plus to add apps, folders and websites, or drop them here.").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 6), spacing: 6) {
                    ForEach(hub.launcher.items) { item in
                        LaunchTile(item: item) {
                            hub.launcher.problem = NSWorkspace.shared.open(item.url) ? nil : "Cannot open \(item.name)."
                            if hub.launcher.problem == nil { hub.onClose() }
                        }
                        .contextMenu {
                            Button("Move to the front") { hub.launcher.moveFirst(item) }
                            Button("Remove") { hub.launcher.remove(item) }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .dropDestination(for: URL.self) { urls, _ in
                for item in urls.compactMap({ LaunchItem($0.absoluteString) }) { hub.launcher.add(item) }
                return !urls.isEmpty
            }
            Divider().overlay(.white.opacity(0.12))
            stats.frame(width: 160)
        }
        .task(id: hub.isOpen) {
            if hub.isOpen { hub.stats.begin() }
            while hub.isOpen, !Task.isCancelled {
                hub.stats.refresh()
                try? await Task.sleep(for: .seconds(hub.stats.processor == nil ? 0.5 : 2))
            }
        }
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("This Mac").font(.system(size: 12, weight: .semibold)).frame(height: 20)
            let stats = hub.stats
            bar("Processor", stats.processor, stats.processor.map { "\(Int(($0 * 100).rounded()))%" })
            bar("Graphics", stats.graphics, stats.graphics.map { "\(Int(($0 * 100).rounded()))%" })
            bar("Memory", stats.memory.map { $0.used / $0.all }, stats.memory.map { "\(Int(($0.used / 1_073_741_824).rounded())) of \(Int(($0.all / 1_073_741_824).rounded())) GB" })
            bar("Disk", stats.disk.map { 1 - $0.free / $0.all }, stats.disk.map { "\(diskSize($0.free)) free" })
            Spacer(minLength: 0)
        }
    }

    private func bar(_ name: String, _ part: Double?, _ words: String?) -> some View {
        let part = min(1, max(0, part ?? 0)), color: Color = part >= 0.9 ? .yellow : .white
        return VStack(spacing: 4) {
            HStack {
                Text(name).foregroundStyle(.secondary)
                Spacer()
                Text(words ?? "–").fontWeight(.semibold).monospacedDigit()
            }
            .font(.system(size: 11))
            GeometryReader { area in
                Capsule().fill(color.opacity(0.18))
                Capsule().fill(color).frame(width: area.size.width * part)
            }
            .frame(height: 4)
        }
        .accessibilityElement(children: .combine)
    }

    private func choose(in folder: URL) {
        let panel = NSOpenPanel()
        panel.directoryURL = folder
        panel.canChooseDirectories = true; panel.canChooseFiles = true; panel.allowsMultipleSelection = true
        panel.prompt = "Add"; panel.message = "Choose what to add to Notch Hub"
        NSApp.activate()
        panel.begin { answer in
            guard answer == .OK else { return }
            MainActor.assumeIsolated { for url in panel.urls { hub.launcher.add(LaunchItem(url: url)) } }
        }
    }
}

private struct LaunchTile: View {
    let item: LaunchItem, open: () -> Void
    @ViewState private var isHovered = false

    var body: some View {
        Button(action: open) {
            VStack(spacing: 3) {
                if item.isWebsite {
                    Text(item.name.prefix(1).uppercased()).font(.system(size: 17, weight: .bold, design: .rounded))
                        .frame(width: 32, height: 32).background(color.gradient, in: .rect(cornerRadius: 8, style: .continuous)).frame(width: 36, height: 36)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 36, height: 36)
                }
                Text(item.name).font(.system(size: 9.5)).lineLimit(1).truncationMode(.middle).foregroundStyle(isHovered ? .white : .secondary)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 3)
            .background(.white.opacity(isHovered ? 0.12 : 0), in: .rect(cornerRadius: 9, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onPointer { isHovered = $0 }.help(item.isWebsite ? item.id : item.url.path).accessibilityLabel("Open \(item.name)")
    }

    /// The same for the same website each time.
    private var color: Color {
        let colors: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green]
        return colors[item.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % colors.count]
    }
}
