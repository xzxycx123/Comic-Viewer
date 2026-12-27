import UIKit
import CryptoKit
import CommonCrypto

// Only for interoperability with the existing JM mobile API.
enum Envelope {
    static func digest(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func token(_ timestamp: String, template: Bool = false) -> String {
        digest(timestamp + (template ? "18comicAPPContent" : "185Hcomic3PAPP7R"))
    }

    static func decode(_ response: Data, timestamp: String) throws -> Object {
        guard let start = response.firstIndex(of: 123), let end = response.lastIndex(of: 125), start < end,
              let json = try JSONSerialization.jsonObject(with: response[start...end]) as? Object else {
            throw ComicError("无法识别接口响应")
        }
        guard string(json["code"] ?? 200) == "200" else {
            throw ComicError("接口请求失败（\(string(json["code"]))）")
        }
        var base64 = string(json["data"]).filter { !$0.isWhitespace }
        while base64.count % 4 != 0 { base64.append("=") }
        guard let bytes = Data(base64Encoded: base64), !bytes.isEmpty, bytes.count % kCCBlockSizeAES128 == 0 else {
            throw ComicError("接口数据不可用")
        }
        let key = Data(token(timestamp).utf8)
        let capacity = bytes.count + kCCBlockSizeAES128
        var output = Data(count: capacity)
        var length = 0
        let status = output.withUnsafeMutableBytes { out in
            bytes.withUnsafeBytes { input in
                key.withUnsafeBytes { secret in
                    CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding), secret.baseAddress,
                            key.count, nil, input.baseAddress, bytes.count, out.baseAddress, capacity, &length)
                }
            }
        }
        guard status == kCCSuccess, let result = try JSONSerialization.jsonObject(with: Data(output.prefix(length))) as? Object else {
            throw ComicError("接口数据格式异常")
        }
        return result
    }
}

actor ComicService {
    nonisolated let source: Source
    private let session: URLSession
    private let timestamp: @Sendable () -> String
    private var servers = ["www.cdnutc.cc", "www.cdnutc.me", "www.cdnhjk.net"]
    private var mirrors = ["cdn-msp.jmapiproxy2.cc", "cdn-msp3.jmapiproxy2.cc", "cdn-msp2.jmapiproxy2.cc"]
    private var version = "2.1.13"
    private var prepared = false
    private let cache = NSCache<NSString, UIImage>()
    private let userAgent = "Mozilla/5.0 (Linux; Android 9; V1938CT Build/PQ3A.190705.11211812; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/91.0.4472.114 Mobile Safari/537.36"

    init(source: Source, session: URLSession = URLSession(configuration: .ephemeral),
         timestamp: @escaping @Sendable () -> String = { String(Int(Date().timeIntervalSince1970)) }) {
        self.source = source
        self.session = session
        self.timestamp = timestamp
        cache.totalCostLimit = 64 * 1024 * 1024
    }

    private func fetch(_ request: URLRequest) async throws -> Data {
        guard source == .jm else { throw ComicError("样例模式已禁用网络") }
        let (bytes, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw ComicError("服务器暂时不可用")
        }
        return bytes
    }

    private func api(_ path: String, _ fields: [String: String] = [:]) async throws -> Object {
        var failure: Error = ComicError("连接失败")
        for host in servers.prefix(path == "setting" ? 1 : servers.count) {
            try Task.checkCancellation()
            do {
                let timestamp = self.timestamp()
                var parts = URLComponents()
                parts.scheme = "https"
                parts.host = host
                parts.path = "/" + path
                if !fields.isEmpty { parts.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) } }
                guard let url = parts.url else { throw ComicError("无效地址") }
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                request.setValue(Envelope.token(timestamp), forHTTPHeaderField: "token")
                request.setValue("\(timestamp),\(version)", forHTTPHeaderField: "tokenparam")
                let result = try Envelope.decode(try await fetch(request), timestamp: timestamp)
                servers = [host] + servers.filter { $0 != host }
                return result
            } catch { failure = error }
        }
        throw failure
    }

    private func prepare() async {
        guard !prepared, source == .jm else { return }
        prepared = true
        guard let setting = try? await api("setting") else {
            if Task.isCancelled { prepared = false }
            return
        }
        let current = string(setting["jm3_version"])
        if !current.isEmpty, current.allSatisfy({ $0.isNumber || $0 == "." }) { version = current }
        let host = string(setting["img_host"]).replacingOccurrences(of: "https://", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if host.contains("."), host.allSatisfy({ $0.isLetter || $0.isNumber || ".-".contains($0) }) {
            mirrors = [host] + mirrors.filter { $0 != host }
        }
    }

    func search(_ query: Query, page: Int = 1) async throws -> Results {
        if source == .sample { return try SampleCatalog().search(query, page: page) }
        await prepare()
        if let id = query.albumID { return try await single(id) }
        let (path, fields) = query.request(page: page)
        let root = try await api(path, fields)
        if let id = validID(root["redirect_aid"]) { return try await single(id) }
        return try Results(root)
    }

    private func single(_ id: String) async throws -> Results {
        Results(single: try await album(id).book)
    }

    func album(_ id: String) async throws -> Album {
        if source == .sample { return try SampleCatalog().album(id) }
        await prepare()
        let root = try await api("album", ["id": id])
        if let parent = validID(root["series_id"]), parent != id {
            return try Album(try await api("album", ["id": parent]), requestedID: parent)
        }
        return try Album(root, requestedID: id)
    }

    func pages(_ chapter: Chapter) async throws -> [Page] {
        if source == .sample {
            let root = try SampleCatalog().chapters[chapter.id] ?? [:]
            return try Page.list(root, for: chapter, threshold: Int.max)
        }
        let root = try await api("chapter", ["id": chapter.id])
        let threshold = await scrambleID(chapter.id)
        return try Page.list(root, for: chapter, threshold: threshold)
    }

    private func scrambleID(_ id: String) async -> Int {
        let stamp = timestamp()
        let fallback = 220980
        guard let host = servers.first,
              let url = URL(string: "https://\(host)/chapter_view_template?id=\(id)&mode=vertical&page=0&app_img_shunt=1&express=off&v=\(stamp)") else { return fallback }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(Envelope.token(stamp, template: true), forHTTPHeaderField: "token")
        request.setValue("\(stamp),\(version)", forHTTPHeaderField: "tokenparam")
        guard let bytes = try? await fetch(request), let body = String(data: bytes, encoding: .utf8),
              let range = body.range(of: #"var\s+scramble_id\s*=\s*[0-9]+\s*;"#, options: .regularExpression),
              let value = Int(body[range].filter(\.isNumber)) else { return fallback }
        return value
    }

    func cover(_ book: Book) async throws -> UIImage {
        try await load("media/albums/\(book.id)_3x4.jpg", page: nil)
    }

    func image(_ page: Page) async throws -> UIImage {
        try await load("media/photos/\(page.chapterID)/\(page.filename)", page: page)
    }

    private func load(_ path: String, page: Page?) async throws -> UIImage {
        let key = "\(path):\(page?.threshold ?? 0)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image: UIImage
        if source == .sample {
            let filename = page?.filename ?? (path as NSString).lastPathComponent
            let url = try SampleCatalog().folder.appendingPathComponent(filename)
            image = try PageImage.decode(Data(contentsOf: url), page: page)
        } else {
            image = try await download(path, page: page)
        }
        if let cg = image.cgImage { cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return image
    }

    private func download(_ path: String, page: Page?) async throws -> UIImage {
        var failure: Error = ComicError("无法加载图片")
        for host in mirrors {
            try Task.checkCancellation()
            do {
                guard let base = URL(string: "https://\(host)") else { continue }
                var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 15)
                request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                request.setValue("https://\(servers[0])/", forHTTPHeaderField: "Referer")
                request.setValue("com.JMComic3.app", forHTTPHeaderField: "X-Requested-With")
                request.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
                let bytes = try await fetch(request)
                try Task.checkCancellation()
                let image = try PageImage.decode(bytes, page: page)
                mirrors = [host] + mirrors.filter { $0 != host }
                return image
            } catch { failure = error }
        }
        throw failure
    }
}
