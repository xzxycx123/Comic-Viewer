import XCTest
import UIKit
@testable import JMGlass

final class JMGlassTests: XCTestCase {
    func testServiceWithInterceptedRequests() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let client = ComicService(source: .jm, session: session, timestamp: { "1700000000" })
        let result = try await client.search(Query(category: "short"))
        let book = try XCTUnwrap(result.books.first)
        XCTAssertEqual(book.title, "Island")
        let album = try await client.album(book.id)
        let pages = try await client.pages(album.chapters[0])
        let image = try await client.image(pages[0])
        XCTAssertEqual(image.size, CGSize(width: 900, height: 1200))
    }

    func testCatalogAndReader() async throws {
        let client = ComicService(source: .sample)
        let found = try await client.search(Query(text: "雾岛"))
        XCTAssertEqual(found.books.map(\.id), ["1001"])
        let album = try await client.album("1001")
        XCTAssertEqual(album.chapters.map(\.id), ["1101", "1102"])
        let pages = try await client.pages(album.chapters[0])
        XCTAssertEqual(pages.map(\.index), [0, 1, 2])
        let single = try await client.album("1002")
        XCTAssertEqual(single.chapters.map(\.id), ["1002"])
        let all = try await client.search(Query())
        var count = 0
        for book in all.books {
            _ = try await client.cover(book)
            let item = try await client.album(book.id)
            for chapter in item.chapters {
                let list = try await client.pages(chapter)
                for page in list {
                    let image = try await client.image(page)
                    XCTAssertEqual(image.cgImage?.width, 900)
                    XCTAssertEqual(image.cgImage?.height, 1200)
                    count += 1
                }
            }
        }
        XCTAssertEqual(count, 14)
    }

    func testPNGAndPDFRoundTrip() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = Files(root: root)
        let client = ComicService(source: .sample)
        let album = try await client.album("1001")
        let pages = try await client.pages(album.chapters[0])
        let page = pages[1]
        let image = try await client.image(page)
        let first = try await disk.save(image, page: page, source: .sample)
        let second = try await disk.save(image, page: page, source: .sample)
        XCTAssertEqual(first.path, root.path + "/Pictures/Sample1101-0002.png")
        XCTAssertEqual(second.lastPathComponent, "Sample1101-0002-2.png")
        let bytes = try Data(contentsOf: first)
        XCTAssertTrue(bytes.starts(with: [137,80,78,71,13,10,26,10]))
        let reopened = try await Files(root: root).read(first)
        XCTAssertEqual(reopened.size, image.size)
        let items = try await disk.list(.pictures)
        XCTAssertEqual(items.count, 2)
        let pdf = try await disk.export(album, using: client) { _ in }
        XCTAssertEqual(CGPDFDocument(pdf as CFURL)?.numberOfPages, 5)
        try Data("corrupt".utf8).write(to: second)
        do { _ = try await disk.read(second); XCTFail("Invalid PNG was accepted") }
        catch { XCTAssertTrue(error is ComicError) }
    }

    @MainActor func testBookmarks() throws {
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let library = Library(source: .sample, defaults: defaults)
        let album = try SampleCatalog().album("1001")
        library.toggle(album.book)
        library.remember(album.book, album.chapters[1], page: 1)
        let again = Library(source: .sample, defaults: defaults)
        XCTAssertEqual(again.history.first?.chapter.id, "1102")
        XCTAssertEqual(again.history.first?.page, 1)
        XCTAssertEqual(again.favorites.first?.id, "1001")
        XCTAssertTrue(Library(source: .jm, defaults: defaults).history.isEmpty)
    }

    func testRequestAndEnvelope() throws {
        XCTAssertEqual(Query(text: "JM 00123").albumID, "123")
        XCTAssertEqual(Query(text: "https://example.invalid/photo/456").albumID, "456")
        XCTAssertNil(Query(text: "chapter 12").albumID)
        let (path, args) = Query(category: "short").request(page: 2)
        XCTAssertEqual(path, "categories/filter")
        XCTAssertEqual(args["c"], "short")
        XCTAssertEqual(args["page"], "2")
        XCTAssertEqual(Query(text: "雾岛").request(page: 1).1["search_query"], "雾岛")
        let response = Data(#"{"code":200,"data":"P84FoWipI6WAik6OY1VXA/1T34aFQf/x76vxtXjoLV8"}"#.utf8)
        let root = try Envelope.decode(response, timestamp: "1700000000")
        XCTAssertEqual(string(root["name"]), "Island")
        XCTAssertThrowsError(try Envelope.decode(Data("{}".utf8), timestamp: "1700000000"))
        let ref = Chapter(id: "1", sort: 1, name: "")
        XCTAssertThrowsError(try Page.list(["images": ["../file.jpg"]], for: ref, threshold: 0))
        XCTAssertThrowsError(try Page.list(["images": []], for: ref, threshold: 0))
    }

    func testStripOrderWithRemainder() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 23), format: format).pngData { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 18))
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 18, width: 4, height: 5))
        }
        let page = Page(chapterID: "230000", index: 0, filename: "a.png", threshold: 220980)
        let image = try XCTUnwrap(PageImage.decode(png, page: page).cgImage)
        let top = try XCTUnwrap(image.cropping(to: CGRect(x: 0, y: 0, width: 4, height: 5)))
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { data in
            let bitmap = try XCTUnwrap(CGContext(data: data.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.draw(top, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        XCTAssertGreaterThan(pixel[0], 240)
        XCTAssertLessThan(pixel[2], 10)
    }
}

// Every URL is intercepted. Unexpected paths fail here and cannot fall through to the network.
private final class MockProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        do {
            let url = try XCTUnwrap(request.url)
            let data: Data
            switch url.path {
            case "/media/photos/42/a1.jpg":
                XCTAssertEqual(url.host, "cdn.example.invalid")
                data = try Data(contentsOf: SampleCatalog().folder.appendingPathComponent("a1.jpg"))
            case "/chapter_view_template":
                data = Data("var scramble_id = 220980;".utf8)
            default:
                let payloads = [
                    "/setting": "AshwVQsvrEfbX0jcInJ2xG9xL4etpr0079ifCrdjwfFNE180Oq95awlzMLuTEJa3k9JkmFB/J2Ld4ZRSKi20Kg==",
                    "/categories/filter": "K+SXukiJE0Ra1ZnX9MYW8rP5I87K1yNbrl/5z5kKmelr2lgfg2Kiwp0nTl6+Fk/jH3En25MBDcS7JwLWUlM6VQ==",
                    "/album": "KV+sQ7bpFrz7AWR4I87mxVB75JfsBNRNr+N2w4tlIQM=",
                    "/chapter": "ajCvM6hzHEBxXXyiu7kKAahUaP/Y4zXtP8n671DneqQ="
                ]
                let payload = try XCTUnwrap(payloads[url.path])
                XCTAssertEqual(request.value(forHTTPHeaderField: "token"), "880c64833265ad47a928afcf1b1220f5")
                if url.path != "/setting" {
                    XCTAssertEqual(request.value(forHTTPHeaderField: "tokenparam"), "1700000000,3.0.0")
                }
                data = try JSONSerialization.data(withJSONObject: ["code": 200, "data": payload])
            }
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
}
