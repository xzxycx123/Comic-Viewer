import SwiftUI
import PDFKit

struct SavedFiles: View {
    @Environment(\.scenePhase) private var phase
    @State private var folder = ExportFolder.pictures
    @State private var urls = [URL]()
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        List {
            Picker("文件类型", selection: $folder) {
                Text("图片").tag(ExportFolder.pictures)
                Text("离线 PDF").tag(ExportFolder.comics)
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            Section {
                if loading { ProgressView() }
                else if let error { Text(error) }
                else if urls.isEmpty {
                    ContentUnavailableView("暂无文件", systemImage: "folder",
                        description: Text(folder == .pictures ? "阅读时点底部的保存按钮即可存下当前页。" : "打开作品详情，选择「下载整本 PDF」。"))
                }
                ForEach(urls, id: \.self) { url in
                    NavigationLink {
                        SavedPreview(url: url)
                    } label: {
                        Label(url.lastPathComponent, systemImage: folder == .pictures ? "photo" : "doc.richtext")
                    }
                }
            } header: {
                Text("JM Glass / \(folder.rawValue)").textCase(nil)
            }
        }
        .navigationTitle("已保存")
        .task(id: folder) { await reload() }
        .refreshable { await reload() }
        .onChange(of: phase) { if phase == .active { Task { await reload() } } }
    }

    private func reload() async {
        let requested = folder
        urls = []
        error = nil
        loading = true
        do {
            let found = try await Files.shared.list(requested)
            guard folder == requested, !Task.isCancelled else { return }
            urls = found
        } catch { self.error = error.localizedDescription }
        loading = false
    }
}

private struct SavedPreview: View {
    let url: URL
    @State private var image: UIImage?
    @State private var pdf: PDFDocument?
    @State private var error: String?
    var body: some View {
        Group {
            if let image { ZoomPage(image: image, tapped: {}) }
            else if let pdf { PDFReader(document: pdf) }
            else if let error { ContentUnavailableView(error, systemImage: "exclamationmark.triangle") }
            else { ProgressView() }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ShareLink(item: url) }
        .toolbar(.hidden, for: .tabBar)
        .task {
            do {
                if url.pathExtension.lowercased() == "png" {
                    image = try await Files.shared.read(url)
                } else if let document = PDFDocument(url: url), !document.isLocked {
                    pdf = document
                } else { throw ComicError("无法打开 PDF") }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct PDFReader: UIViewRepresentable {
    let document: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = document
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}
