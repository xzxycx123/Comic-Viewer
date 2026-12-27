import SwiftUI

struct Detail: View {
    @Environment(Library.self) private var library
    let book: Book
    var autoRead = false
    @State private var album: Album?
    @State private var failure: String?
    @State private var retry = 0
    @State private var start: Start?
    @State private var exporting = false
    @State private var written = 0
    @State private var result: String?

    private struct Start: Identifiable {
        let chapter: Chapter
        let page: Int
        var id: String { chapter.id }
    }

    var body: some View {
        Group {
            if let album {
                content(album)
                    .fullScreenCover(item: $start) { position in
                        Reader(album: album, chapter: position.chapter, page: position.page)
                    }
                    .task(id: exporting) {
                        if exporting { await export(album) }
                    }
            } else if let failure {
                Retry(message: failure) { retry += 1 }
            } else { ProgressView("读取作品…") }
        }
        .navigationTitle("作品详情")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: retry) {
            guard album == nil else { return }
            failure = nil
            do {
                let value = try await library.client.album(book.id)
                try Task.checkCancellation()
                album = value
                if autoRead { start = resume(value) }
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    private func resume(_ value: Album) -> Start {
        if let mark = library.history.first(where: { $0.id == value.book.id }),
           let chapter = value.chapters.first(where: { $0.id == mark.chapter.id }) {
            return Start(chapter: chapter, page: mark.page)
        }
        return Start(chapter: value.chapters[0], page: 0)
    }

    private func content(_ value: Album) -> some View {
        let item = value.book
        let favorite = library.favorites.contains { $0.id == item.id }
        let mark = library.history.first { $0.id == item.id }
        return List {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 16) {
                        Cover(book: item).frame(width: 118)
                        VStack(alignment: .leading, spacing: 9) {
                            Text(item.title).font(.title3.bold())
                            Text(item.author).foregroundStyle(.secondary)
                            Text("JM\(item.id)  ·  \(value.chapters.count) 话").font(.caption.monospacedDigit())
                            if item.likes > 0 { Label("\(item.likes)", systemImage: "heart").font(.caption) }
                        }
                    }
                    if !item.tags.isEmpty {
                        Text(item.tags.prefix(8).map { "#" + $0 }.joined(separator: "  ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if !value.summary.isEmpty { Text(value.summary).font(.callout) }
                    if let mark {
                        Text("上次读到 \(mark.chapter.title) · 第 \(mark.page + 1) 页").font(.footnote).foregroundStyle(.secondary)
                    }
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 12) {
                            Button { start = resume(value) } label: {
                                Label(mark == nil ? "开始阅读" : "继续阅读", systemImage: "book.fill").frame(maxWidth: .infinity)
                            }.buttonStyle(.glassProminent)
                            Button(favorite ? "取消收藏" : "收藏", systemImage: favorite ? "heart.fill" : "heart") {
                                library.toggle(item)
                            }.labelStyle(.iconOnly).buttonStyle(.glass).tint(favorite ? .pink : .primary)
                        }.controlSize(.large)
                    }
                }.padding(.vertical, 10)
            }.listRowBackground(Color.clear)
            Section {
                Button {
                    exporting.toggle()
                } label: {
                    if exporting {
                        Label("已写入 \(written) 页 · 取消", systemImage: "stop.circle")
                    } else {
                        Label("下载整本 PDF", systemImage: "arrow.down.doc")
                    }
                }
            } footer: {
                if let result { Text(result) }
                else { Text("下载时请留在详情页。完成后可在「已保存」中离线阅读。") }
            }
            Section("章节") {
                ForEach(value.chapters) { chapter in
                    Button {
                        start = Start(chapter: chapter, page: 0)
                    } label: {
                        HStack {
                            Text(chapter.title).foregroundStyle(.primary)
                            Spacer()
                            if chapter.id == mark?.chapter.id { Image(systemName: "bookmark.fill") }
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
    }

    private func export(_ value: Album) async {
        result = nil
        written = 0
        do {
            let url = try await Files.shared.export(value, using: library.client) { count in
                await MainActor.run { written = count }
            }
            result = "已保存至 JMComics/\(url.lastPathComponent)"
        } catch {
            if Task.isCancelled { return }
            result = error.localizedDescription
        }
        exporting = false
    }
}
