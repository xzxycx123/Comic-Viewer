import SwiftUI
import Observation

struct Bookmark: Codable, Identifiable {
    let book: Book
    var id: String { book.id }
    let chapter: ChapterPosition
    let page: Int

    struct ChapterPosition: Codable {
        let id: String
        let title: String
    }
}

@MainActor @Observable
final class Library {
    let client: ComicService
    private let defaults: UserDefaults
    private let key: String
    private(set) var favorites: [Book]
    private(set) var history: [Bookmark]

    init(source: Source, defaults: UserDefaults = .standard) {
        client = ComicService(source: source)
        self.defaults = defaults
        key = source.rawValue
        favorites = (try? JSONDecoder().decode([Book].self, from: defaults.data(forKey: source.rawValue + ".favorites") ?? Data())) ?? []
        history = (try? JSONDecoder().decode([Bookmark].self, from: defaults.data(forKey: source.rawValue + ".history") ?? Data())) ?? []
    }

    func toggle(_ book: Book) {
        if favorites.contains(where: { $0.id == book.id }) { favorites.removeAll { $0.id == book.id } }
        else { favorites.insert(book, at: 0) }
        defaults.set(try? JSONEncoder().encode(favorites), forKey: key + ".favorites")
    }

    func remember(_ book: Book, _ chapter: Chapter, page: Int) {
        let mark = Bookmark(book: book, chapter: .init(id: chapter.id, title: chapter.title), page: page)
        history.removeAll { $0.id == book.id }
        history.insert(mark, at: 0)
        history = Array(history.prefix(200))
        defaults.set(try? JSONEncoder().encode(history), forKey: key + ".history")
    }

    func clearHistory() {
        history = []
        defaults.removeObject(forKey: key + ".history")
    }
}

@main
struct JMGlassApp: App {
    @AppStorage("source") private var source: Source = .sample
    @AppStorage("theme") private var theme = 0

    private var startupSource: Source {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            NSClassFromString("XCTestCase") != nil { return .sample }
        return source
    }

    var body: some Scene {
        WindowGroup {
            Home(source: startupSource)
                .id(source)
                .preferredColorScheme(theme == 0 ? nil : (theme == 1 ? .light : .dark))
        }
    }
}

struct Home: View {
    @State private var library: Library
    @State private var settings = false

    init(source: Source) {
        _library = State(initialValue: Library(source: source))
    }

    var body: some View {
        TabView {
            Tab("发现", systemImage: "safari") {
                NavigationStack {
                    Discovery()
                        .toolbar {
                            Button("设置", systemImage: "gearshape") { settings = true }
                        }
                }
            }
            Tab("书架", systemImage: "books.vertical") {
                NavigationStack { Shelf() }
            }
            Tab("已保存", systemImage: "folder") {
                NavigationStack { SavedFiles() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $settings) { Settings() }
        .environment(library)
    }
}

struct Settings: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("source") private var source: Source = .sample
    @AppStorage("vertical") private var vertical = false
    @AppStorage("theme") private var theme = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("内容来源", selection: $source) {
                        ForEach(Source.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    Text("本地样例可离线阅读。选择 JM Comic 后将连接第三方服务，两个来源的书架各自保留。")
                }
                Section("阅读") {
                    Picker("翻页方式", selection: $vertical) {
                        Text("左右翻页").tag(false)
                        Text("上下滚动").tag(true)
                    }
                    Picker("外观", selection: $theme) {
                        Text("跟随系统").tag(0)
                        Text("浅色").tag(1)
                        Text("深色").tag(2)
                    }
                }
                Section("在「文件」中查看") {
                    Label("JM Glass / Pictures", systemImage: "photo")
                    Label("JM Glass / JMComics", systemImage: "doc.richtext")
                }
            }
            .navigationTitle("设置")
            .toolbar { Button("完成") { dismiss() } }
        }
    }
}

struct Retry: View {
    let message: String
    let action: () -> Void
    var body: some View {
        ContentUnavailableView {
            Label("加载失败", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("重试", action: action).buttonStyle(.glass)
        }
    }
}
