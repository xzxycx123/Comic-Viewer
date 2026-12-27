import Foundation

struct ComicError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Source: String, CaseIterable {
    case sample, jm
    var title: String { self == .sample ? "本地样例" : "JM Comic" }
}

struct Query: Equatable {
    var text = ""
    var order = "mr"
    var category = ""
    var keyword: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var albumID: String? {
        for pattern in [#"^((?:jm)?\s*)([0-9]+)$"#, #"(/(?:album|photo)/|[?&](?:id|album_id|photo_id|aid)=)([0-9]+)"#] {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: keyword, range: NSRange(keyword.startIndex..., in: keyword)),
               let range = Range(match.range(at: 2), in: keyword) {
                return validID(String(keyword[range]))
            }
        }
        return nil
    }

    func request(page: Int) -> (String, [String: String]) {
        var fields = ["page": String(page), "o": order]
        if keyword.isEmpty {
            fields["c"] = category
            fields["order"] = ""
            return ("categories/filter", fields)
        }
        fields["main_tag"] = "0"
        fields["search_query"] = keyword
        fields["t"] = "a"
        return ("search", fields)
    }
}

typealias Object = [String: Any]

func string(_ field: Any?) -> String {
    if let number = field as? NSNumber { return number.stringValue }
    return (field as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

func validID(_ value: Any?) -> String? {
    let digits = string(value).drop(while: { $0 == "0" })
    guard (1...10).contains(digits.count), digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
    return String(digits)
}

private func labels(_ value: Any?) -> [String] {
    let values = value as? [Any] ?? [string(value)]
    return values.map { string(($0 as? Object)?["name"] ?? $0) }.filter { !$0.isEmpty }
}

struct Book: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let author: String
    let tags: [String]
    let likes: Int

    init?(_ item: Object) {
        guard let id = validID(item["id"]) else { return nil }
        self.id = id
        let name = string(item["name"])
        title = name.isEmpty ? "JM\(id)" : name
        let authors = labels(item["author"])
        author = authors.isEmpty ? "未知作者" : authors.joined(separator: " / ")
        tags = labels(item["tags"] ?? item["tag"])
        likes = Int(string(item["likes"]).replacingOccurrences(of: ",", with: "")) ?? 0
    }
}

struct Results {
    let books: [Book]
    let total: Int

    init(single book: Book) {
        books = [book]
        total = 1
    }

    init(_ root: Object) throws {
        guard let items = root["content"] as? [Object] else { throw ComicError("作品列表格式错误") }
        books = items.compactMap { Book($0) }
        total = Int(string(root["total"])) ?? books.count
    }
}

struct Chapter: Identifiable, Hashable {
    let id: String
    let sort: Int
    let name: String
    var title: String { name.isEmpty ? "第 \(sort) 话" : name }
}

struct Album {
    let book: Book
    let summary: String
    let chapters: [Chapter]
    let pageCount: Int

    init(_ root: Object, requestedID: String) throws {
        var fields = root
        fields["id"] = validID(root["id"]) ?? requestedID
        guard let book = Book(fields), !string(root["name"]).isEmpty else { throw ComicError("未找到 JM\(requestedID)") }
        self.book = book
        summary = string(root["description"])
        pageCount = Int(string(root["total_photos"])) ?? 0
        var seen = Set<Int>()
        var ids = Set<String>()
        var parts = [Chapter]()
        for (offset, row) in (root["series"] as? [Object] ?? []).enumerated() {
            let order = Int(string(row["sort"])) ?? offset + 1
            guard let id = validID(row["id"]), !seen.contains(order), ids.insert(id).inserted else { continue }
            seen.insert(order)
            parts.append(Chapter(id: id, sort: order, name: string(row["name"])))
        }
        chapters = parts.isEmpty ? [Chapter(id: book.id, sort: 1, name: book.title)] : parts.sorted { $0.sort < $1.sort }
    }
}

struct Page: Hashable {
    let chapterID: String
    let index: Int
    let filename: String
    let threshold: Int

    static func list(_ root: Object, for chapter: Chapter, threshold: Int) throws -> [Page] {
        guard let names = root["images"] as? [String], !names.isEmpty else { throw ComicError("章节没有图片") }
        return try names.enumerated().map { index, name in
            let file = String(name.prefix(while: { $0 != "?" }))
            guard !file.isEmpty, file != ".", file != "..", !file.contains("/"), !file.contains("\\") else {
                throw ComicError("图片文件名无效")
            }
            return Page(chapterID: validID(root["id"]) ?? chapter.id, index: index, filename: file, threshold: threshold)
        }
    }
}

struct SampleCatalog {
    let folder: URL
    let albums: [Object]
    let chapters: [String: Object]

    init(bundle: Bundle = .main) throws {
        guard let url = bundle.url(forResource: "catalog", withExtension: "json", subdirectory: "Sample"),
              let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Object,
              let albums = json["albums"] as? [Object],
              let chapters = json["chapters"] as? [String: Object] else { throw ComicError("缺少本地样例") }
        self.folder = url.deletingLastPathComponent()
        self.albums = albums
        self.chapters = chapters
    }

    func search(_ query: Query, page: Int) throws -> Results {
        var matches = albums.filter { item in
            guard let book = Book(item) else { return false }
            if let id = query.albumID { return id == book.id }
            if query.keyword.isEmpty { return query.category.isEmpty || string(item["slug"]) == query.category }
            return ([book.title, book.author] + book.tags).joined().localizedCaseInsensitiveContains(query.keyword)
        }
        if query.order == "mp" { matches.sort { (Book($0)?.likes ?? 0) > (Book($1)?.likes ?? 0) } }
        return try Results(["total": matches.count, "content": page == 1 ? matches : []])
    }

    func album(_ id: String) throws -> Album {
        guard let item = albums.first(where: { validID($0["id"]) == id }) else { throw ComicError("本地样例中没有这本作品") }
        return try Album(item, requestedID: id)
    }
}
