import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    @State private var isDropTargeted = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 218)
            Divider().opacity(0.6)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { ToastOverlay().padding(.horizontal, 20) }
        }
        .frame(minWidth: 980, minHeight: 640)
        .overlay { if isDropTargeted { dropOverlay } }
        .onDrop(of: [UTType.fileURL.identifier], isTargeted: $isDropTargeted, perform: handleDrop)
        .sheet(isPresented: Binding(
            get: { !appState.hasCompletedOnboarding },
            set: { if !$0 { appState.completeOnboarding() } }
        )) {
            WelcomeView()
                .environmentObject(appState)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch appState.sidebarSection {
        case .library:
            LibraryView()
        case .current:
            CurrentDesktopView()
        case .playlists:
            PlaylistsView()
        case .settings:
            SettingsView()
        }
    }

    private var dropOverlay: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(0.94)
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(DG.indigo, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .padding(14)
            VStack(spacing: 10) {
                Image(systemName: "square.and.arrow.down.on.square")
                    .font(.system(size: 36, weight: .medium))
                Text(L10n.t("松开即可导入壁纸"))
                    .font(.system(size: 16, weight: .semibold))
                Text(L10n.t("支持图片、视频以及包含壁纸的文件夹"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(DG.indigo)
        }
        .allowsHitTesting(false)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !files.isEmpty else { return false }
        let group = DispatchGroup()
        var urls = [URL?](repeating: nil, count: files.count)
        for (index, provider) in files.enumerated() {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL?
                if let data = item as? Data { url = URL(dataRepresentation: data, relativeTo: nil) }
                else if let text = item as? String { url = URL(string: text) }
                else { url = item as? URL }
                DispatchQueue.main.async {
                    if let url, url.isFileURL { urls[index] = url }
                    group.leave()
                }
            }
        }
        group.notify(queue: .main) {
            let resolved = urls.compactMap { $0 }
            if resolved.isEmpty { appState.scheduleToast(L10n.t("没有找到可导入的图片或视频"), kind: .info) }
            else { appState.importURLs(resolved) }
        }
        return true
    }
}
