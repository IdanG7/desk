import AppKit
import DeskCore
import SwiftUI
import UniformTypeIdentifiers

/// In-process drag payload for reordering tiles. Registered with `.ownProcess`
/// visibility so a tile dragged out of desk carries nothing Finder could copy.
enum LauncherDrag {
    static let pinType = UTType(importedAs: "local.desk.launcher-pin")

    static func provider(for index: Int) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: pinType.identifier, visibility: .ownProcess) { completion in
            completion(Data(String(index).utf8), nil)
            return nil
        }
        return provider
    }
}

/// Accepts a reordered tile or `.app` bundles from Finder, inserting at `index`
/// (nil = the end).
struct LauncherDropDelegate: DropDelegate {
    let model: LauncherModel
    let index: Int?
    @Binding var isTargeted: Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [LauncherDrag.pinType, .fileURL])
    }

    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: info.hasItemsConforming(to: [LauncherDrag.pinType]) ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        let model = self.model
        let target = index
        if let provider = info.itemProviders(for: [LauncherDrag.pinType]).first {
            provider.loadDataRepresentation(forTypeIdentifier: LauncherDrag.pinType.identifier) { data, _ in
                guard let data, let source = Int(String(decoding: data, as: UTF8.self)) else { return }
                Task { @MainActor in model.move(from: source, to: target ?? Int.max) }
            }
            return true
        }
        let providers = info.itemProviders(for: [.fileURL])
        guard !providers.isEmpty else { return false }
        for provider in providers {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                Task { @MainActor in model.add(urls: [url], at: target) }
            }
        }
        return true
    }
}

struct LauncherWidgetView: View {
    let model: LauncherModel
    @State private var gridTargeted = false

    private var iconSize: CGFloat { CGFloat(model.config.iconSize) }
    private var showLabels: Bool { model.config.showLabels }
    private var cellWidth: CGFloat { showLabels ? max(iconSize + 20, 64) : iconSize + 10 }

    var body: some View {
        ZStack(alignment: .bottom) {
            if model.tiles.isEmpty {
                emptyState
            } else {
                grid
            }
            if let message = model.message {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(.black.opacity(0.55)))
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.message)
        .onDrop(of: [LauncherDrag.pinType, .fileURL],
                delegate: LauncherDropDelegate(model: model, index: nil, isTargeted: $gridTargeted))
        .overlay {
            if gridTargeted {
                RoundedRectangle(cornerRadius: PanelSurfaceView.cornerRadius - 2)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 1)
                    .padding(2)
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: cellWidth, maximum: cellWidth + 24), spacing: 4)],
                      spacing: 6) {
                ForEach(model.tiles) { tile in
                    LauncherTileView(model: model, tile: tile, iconSize: iconSize, showLabels: showLabels,
                                     isFirst: tile.index == 0, isLast: tile.index == model.tiles.count - 1)
                }
                AddTileView(iconSize: iconSize, showLabels: showLabels, action: model.chooseApplications)
            }
            .padding(10)
        }
    }

    private var emptyState: some View {
        Button(action: model.chooseApplications) {
            VStack(spacing: 6) {
                Image(systemName: "plus.square.dashed")
                    .font(.system(size: 22, weight: .light))
                Text("Add applications")
                    .font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Choose applications, or drop them here from Finder")
    }
}

private struct LauncherTileView: View {
    let model: LauncherModel
    let tile: LauncherTile
    let iconSize: CGFloat
    let showLabels: Bool
    let isFirst: Bool
    let isLast: Bool
    @State private var hovering = false
    @State private var dropTargeted = false

    private var isMissing: Bool { tile.url == nil }

    var body: some View {
        VStack(spacing: 4) {
            icon
                .frame(width: iconSize, height: iconSize)
            if showLabels {
                Text(tile.name)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(isMissing ? .tertiary : .secondary)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 6)
            .fill(.white.opacity(dropTargeted ? 0.14 : (hovering ? 0.08 : 0))))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { model.launch(tile) }
        .help(isMissing ? "\(tile.name) could not be found at \(ApplicationLauncher.abbreviated(tile.pin.path))" : tile.name)
        .onDrag { LauncherDrag.provider(for: tile.index) }
        .onDrop(of: [LauncherDrag.pinType, .fileURL],
                delegate: LauncherDropDelegate(model: model, index: tile.index, isTargeted: $dropTargeted))
        .contextMenu {
            if !isMissing {
                Button("Open") { model.launch(tile) }
                Button("Show in Finder") { model.reveal(tile) }
                Divider()
            }
            Button("Move Left") { model.move(tile, by: -1) }.disabled(isFirst)
            Button("Move Right") { model.move(tile, by: 1) }.disabled(isLast)
            Divider()
            Button("Remove") { model.remove(tile) }
        }
    }

    @ViewBuilder private var icon: some View {
        if let image = model.icon(for: tile) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "questionmark.app.dashed")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .fontWeight(.ultraLight)
                .foregroundStyle(.secondary)
                .padding(iconSize * 0.08)
                .opacity(0.5)
        }
    }
}

private struct AddTileView: View {
    let iconSize: CGFloat
    let showLabels: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: iconSize * 0.22)
                    .strokeBorder(.white.opacity(hovering ? 0.35 : 0.18), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .overlay(Image(systemName: "plus").font(.system(size: iconSize * 0.32, weight: .light)))
                    .foregroundStyle(.secondary)
                    .frame(width: iconSize * 0.8, height: iconSize * 0.8)
                    .frame(width: iconSize, height: iconSize)
                if showLabels {
                    Text("Add").font(.system(size: 11)).foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Add applications")
    }
}
