import SwiftUI
import AppKit

/// An app in the Dock.
struct DockApp: Identifiable {
    let url: URL
    let name: String
    let icon: NSImage
    var id: String { url.path }

    init(url: URL) {
        self.url = url.standardizedFileURL
        name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        icon = NSWorkspace.shared.icon(forFile: url.path)
    }

    /// The Dock's apps from left to right: Finder, the ones kept in the Dock, then any
    /// other app that's running. Read from the Dock's preferences, so it needs no
    /// permission. Folders, files and the Trash are left out.
    static func current() -> [DockApp] {
        var urls = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, domain) as? [[String: Any]] ?? []
        for tile in tiles {
            let data = (tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any]
            if let text = data?["_CFURLString"] as? String, let url = URL(string: text), url.isFileURL {
                urls.append(url)
            }
        }
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        urls += running.compactMap(\.bundleURL)

        var seen: Set<String> = []
        return urls.map(\.standardizedFileURL)
            .filter { seen.insert($0.path).inserted && FileManager.default.fileExists(atPath: $0.path) }
            .map(DockApp.init)
    }
}

/// The strip of Dock apps shown while sliding, at the bottom of the screen. Sliding moves
/// the highlight and lifting the finger opens that app.
final class DockSwitcher {
    final class Model: ObservableObject {
        @Published var apps: [DockApp] = []
        @Published var selected = 0
        @Published var iconSize: CGFloat = 48
    }

    private let model = Model()
    private var panel: NSPanel?

    /// Shows the strip with the frontmost app highlighted. False if there's nothing to show.
    func begin() -> Bool {
        let apps = DockApp.current()
        guard !apps.isEmpty else { return false }
        let front = NSWorkspace.shared.frontmostApplication?.bundleURL?.standardizedFileURL.path
        model.apps = apps
        model.selected = apps.firstIndex { $0.url.path == front } ?? 0

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        // Shrink the icons when the Dock holds more than the screen is wide.
        model.iconSize = min(48, max(16, (area.width - 60) / (CGFloat(apps.count) + DockStripView.extra) - DockStripView.gap))

        let host = NSHostingView(rootView: DockStripView(model: model))
        let size = host.fittingSize
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel
        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 18
        blur.layer?.masksToBounds = true
        host.frame = blur.bounds
        blur.addSubview(host)
        panel.contentView = blur
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.minY + 12,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        return true
    }

    /// Moves the highlight, stopping at both ends. False if it couldn't move.
    func move(_ by: Int) -> Bool {
        let next = min(max(model.selected + by, 0), model.apps.count - 1)
        guard next != model.selected else { return false }
        model.selected = next
        return true
    }

    /// Opens the highlighted app, or brings it forward if it's running.
    func commit() {
        if model.apps.indices.contains(model.selected) {
            NSWorkspace.shared.openApplication(at: model.apps[model.selected].url,
                                               configuration: NSWorkspace.OpenConfiguration())
        }
        cancel()
    }

    func cancel() { panel?.orderOut(nil) }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        return panel
    }
}

struct DockStripView: View {
    @ObservedObject var model: DockSwitcher.Model
    static let gap: CGFloat = 8
    /// How much bigger the highlighted app is, and the ones either side of it.
    private static let zoom: CGFloat = 1.7, nearZoom: CGFloat = 1.25
    /// The extra width the magnified icons take, in icons.
    static let extra = (zoom - 1) + 2 * (nearZoom - 1)

    private func scale(_ index: Int) -> CGFloat {
        switch abs(index - model.selected) {
        case 0: Self.zoom
        case 1: Self.nearZoom
        default: 1
        }
    }

    var body: some View {
        // Fixed, so the strip stays still while the icons inside it grow and shrink.
        let width = max(160, (CGFloat(model.apps.count) + Self.extra) * model.iconSize + CGFloat(model.apps.count) * Self.gap)
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(model.apps.enumerated()), id: \.element.id) { index, app in
                    let size = model.iconSize * scale(index)
                    Image(nsImage: app.icon)
                        .resizable().interpolation(.high)
                        .frame(width: size, height: size)
                        .padding(Self.gap / 2)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.primary.opacity(index == model.selected ? 0.18 : 0)))
                }
            }
            .frame(width: width, height: model.iconSize * Self.zoom + Self.gap, alignment: .bottom)
            .animation(.easeOut(duration: 0.12), value: model.selected)
            Text(model.apps.indices.contains(model.selected) ? model.apps[model.selected].name : "")
                .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                // A long name must not widen the strip as the highlight moves.
                .frame(width: width)
        }
        .padding(12)
        .fixedSize()
    }
}
