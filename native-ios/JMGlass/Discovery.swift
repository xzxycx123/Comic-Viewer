import SwiftUI

struct Cover: View {
    @Environment(Library.self) private var library
    let book: Book
    @State private var picture: UIImage?
    @State private var failed = false

    var body: some View {
        Color.secondary.opacity(0.10)
            .aspectRatio(0.75, contentMode: .fit)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else if failed {
                    Image(systemName: "book.closed").font(.title2).foregroundStyle(.secondary)
                } else { ProgressView() }
            }
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityHidden(true)
            .task(id: book.id) {
                picture = nil
                failed = false
                do { picture = try await library.client.cover(book) }
                catch { failed = !Task.isCancelled }
            }
    }
}

struct Discovery: View {
    @Environment(Library.self) private var library
    @State private var query = Query()
    @State private var books = [Book]()
    @State private var error: String?
    @State private var page = 1
    @State private var more = false
    @State private var loading = true
    @State private var retry = 0
    private let columns = [GridItem(.adaptive(minimum: 146, maximum: 220), spacing: 16, alignment: .top)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if query.keyword.isEmpty, let mark = library.history.first {
                    NavigationLink {
                        Detail(book: mark.book, autoRead: true)
                    } label: {
                        BookRow(book: mark.book, note: "续读 · \(mark.chapter.title) · 第 \(mark.page + 1) 页")
                            .padding(12)
                            .background(.quaternary, in: .rect(cornerRadius: 22))
                    }.buttonStyle(.plain)
                }
                HStack {
                    Text(query.keyword.isEmpty ? library.client.source.title : "搜索结果")
                        .font(.title3.bold())
                    Spacer()
                    if query.keyword.isEmpty {
                        Picker("分类", selection: $query.category) {
                            Text("全部").tag("")
                            Text("单本").tag("single")
                            Text("短篇").tag("short")
                            Text("其他").tag("another")
                        }.pickerStyle(.menu)
                    }
                    Picker("排序", selection: $query.order) {
                        Text("最新").tag("mr")
                        Text("人气").tag("mp")
                        if library.client.source == .jm {
                            Text("周榜").tag("mv_w")
                            Text("月榜").tag("mv_m")
                            Text("最多观看").tag("mv")
                        }
                    }.pickerStyle(.menu)
                }
                LazyVGrid(columns: columns, spacing: 24) {
                    ForEach(books) { book in
                        NavigationLink {
                            Detail(book: book)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Cover(book: book).padding(.bottom, 4)
                                Text(book.title).font(.headline).lineLimit(2)
                                Text(book.author).foregroundStyle(.secondary).font(.subheadline).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let error {
                    Retry(message: error) { retry += 1 }
                } else if books.isEmpty {
                    ContentUnavailableView.search(text: query.keyword)
                } else if more {
                    Button("加载更多") { page += 1 }.buttonStyle(.glass).frame(maxWidth: .infinity)
                }
            }.padding()
        }
        .navigationTitle("发现")
        .searchable(text: $query.text, prompt: "关键词、JM 编号或作品链接")
        .onChange(of: query) { page = 1 }
        .task(id: SearchTask(query: query, page: page, retry: retry)) {
            await load(query, number: page)
        }
        .refreshable { page = 1; retry += 1 }
    }

    private struct SearchTask: Equatable {
        let query: Query
        let page: Int
        let retry: Int
    }

    private func load(_ request: Query, number: Int) async {
        loading = true
        error = nil
        if number == 1 { books = [] }
        do {
            if !request.keyword.isEmpty { try await Task.sleep(for: .milliseconds(350)) }
            let result = try await library.client.search(request, page: number)
            try Task.checkCancellation()
            var ids = Set(books.map(\.id))
            let batch = result.books.filter { ids.insert($0.id).inserted }
            books += batch
            more = !batch.isEmpty && books.count < result.total
        } catch {
            if Task.isCancelled { return }
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct BookRow: View {
    let book: Book
    let note: String
    var body: some View {
        HStack(spacing: 14) {
            Cover(book: book).frame(width: 66)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title).font(.headline).lineLimit(2)
                Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Text(note).font(.caption.bold()).foregroundStyle(.tint).lineLimit(2)
            }
            Spacer()
        }.contentShape(Rectangle())
    }
}

struct Shelf: View {
    @Environment(Library.self) private var library
    @State private var favorites = true
    @State private var confirm = false
    var body: some View {
        List {
            Picker("书架内容", selection: $favorites) {
                Text("收藏").tag(true)
                Text("阅读历史").tag(false)
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if favorites {
                ForEach(library.favorites) { book in
                    NavigationLink { Detail(book: book) } label: {
                        BookRow(book: book, note: "JM\(book.id)")
                    }.swipeActions {
                        Button("取消收藏", role: .destructive) { library.toggle(book) }
                    }
                }
            } else {
                ForEach(library.history) { mark in
                    NavigationLink { Detail(book: mark.book, autoRead: true) } label: {
                        BookRow(book: mark.book, note: "\(mark.chapter.title) · 第 \(mark.page + 1) 页")
                    }
                }
            }
            if favorites ? library.favorites.isEmpty : library.history.isEmpty {
                ContentUnavailableView(favorites ? "还没有收藏" : "暂无阅读记录", systemImage: "book.closed")
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("书架")
        .toolbar {
            if !favorites && !library.history.isEmpty {
                Button("清空") { confirm = true }
            }
        }
        .confirmationDialog("清空当前来源的阅读历史？", isPresented: $confirm, titleVisibility: .visible) {
            Button("清空历史", role: .destructive) { library.clearHistory() }
        }
    }
}
