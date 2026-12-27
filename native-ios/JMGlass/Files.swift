import UIKit
import ImageIO

enum PageImage {
    static func segments(_ page: Page) -> Int {
        guard let id = Int(page.chapterID), id >= page.threshold else { return 0 }
        if id < 268850 { return 10 }
        let stem = (page.filename as NSString).deletingPathExtension
        let last = Envelope.digest("\(id)\(stem)").utf8.last ?? 0
        return Int(last) % (id < 421926 ? 10 : 8) * 2 + 2
    }

    static func decode(_ data: Data, page: Page?) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 40_000_000 / height,
              let image = UIImage(data: data) else { throw ComicError("图片损坏或尺寸过大") }
        guard let page else { return image }
        let count = segments(page)
        guard count > 0 else { return image }
        guard count <= height, let original = image.cgImage,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw ComicError("无法还原图片")
        }
        // CGImage cropping starts at the top, while the drawing context starts at the bottom.
        let unit = height / count
        var top = 0
        for i in 0..<count {
            let rows = unit + (i == 0 ? height % count : 0)
            let src = CGRect(x: 0, y: height - top - rows, width: width, height: rows)
            guard let strip = original.cropping(to: src) else { throw ComicError("无效分片") }
            context.draw(strip, in: src)
            top += rows
        }
        guard let result = context.makeImage() else { throw ComicError("图片还原失败") }
        return UIImage(cgImage: result)
    }
}

enum ExportFolder: String {
    case pictures = "Pictures"
    case comics = "JMComics"
    var suffix: String { self == .pictures ? "png" : "pdf" }
}

actor Files {
    static let shared = Files(root: URL.documentsDirectory)
    let root: URL

    init(root: URL) { self.root = root }

    private func directory(_ folder: ExportFolder) throws -> URL {
        let url = root.appendingPathComponent(folder.rawValue, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw ComicError("保存目录不能是符号链接")
        }
        return url
    }

    func list(_ folder: ExportFolder) throws -> [URL] {
        let url = try directory(folder)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
            .filter {
                guard $0.pathExtension.lowercased() == folder.suffix,
                      let values = try? $0.resourceValues(forKeys: keys) else { return false }
                return values.isRegularFile == true && values.isSymbolicLink != true
            }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
    }

    func read(_ url: URL) throws -> UIImage {
        let parent = try directory(.pictures)
        guard url.deletingLastPathComponent().standardizedFileURL.path == parent.standardizedFileURL.path,
              url.pathExtension.lowercased() == "png",
              try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
            throw ComicError("图片路径无效")
        }
        let bytes = try Data(contentsOf: url)
        guard bytes.starts(with: [137,80,78,71,13,10,26,10]) else { throw ComicError("文件并非 PNG") }
        return try PageImage.decode(bytes, page: nil)
    }

    func save(_ image: UIImage, page: Page, source: Source) throws -> URL {
        guard let id = validID(page.chapterID), page.index >= 0, page.index < Int.max,
              let png = image.pngData() else { throw ComicError("无法编码 PNG") }
        let prefix = source == .sample ? "Sample" : "JM"
        let stem = "\(prefix)\(id)-\(String(format: "%04ld", page.index + 1))"
        let folder = try directory(.pictures)
        let staging = folder.appendingPathComponent(".\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: staging) }
        try png.write(to: staging, options: .atomic)
        let check = try read(staging)
        guard check.cgImage?.width == image.cgImage?.width, check.cgImage?.height == image.cgImage?.height else {
            throw ComicError("PNG 回读尺寸不一致")
        }
        return try publish(staging, to: folder, name: stem, suffix: "png")
    }

    // A same-directory rename publishes only complete files and never overwrites another export.
    private func publish(_ temp: URL, to folder: URL, name: String, suffix: String) throws -> URL {
        var copy = 1
        while true {
            let leaf = copy == 1 ? name : "\(name)-\(copy)"
            let url = folder.appendingPathComponent(leaf).appendingPathExtension(suffix)
            if !FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.moveItem(at: temp, to: url)
                return url
            }
            copy += 1
        }
    }

    func export(_ album: Album, using client: ComicService, progress: @Sendable (Int) async -> Void) async throws -> URL {
        let folder = try directory(.comics)
        let temp = folder.appendingPathComponent(".\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: temp) }
        guard let pdf = CGContext(temp as CFURL, mediaBox: nil, nil) else { throw ComicError("无法创建 PDF") }
        var count = 0
        do {
            for chapter in album.chapters {
                let pages = try await client.pages(chapter)
                for page in pages {
                    try Task.checkCancellation()
                    let image = try await client.image(page)
                    guard let cg = image.cgImage else { throw ComicError("无法添加 PDF 页面") }
                    var box = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
                    pdf.beginPage(mediaBox: &box)
                    pdf.draw(cg, in: box)
                    pdf.endPage()
                    count += 1
                    await progress(count)
                }
            }
        } catch {
            pdf.closePDF()
            throw error
        }
        pdf.closePDF()
        try Task.checkCancellation()
        guard count > 0, CGPDFDocument(temp as CFURL)?.numberOfPages == count else { throw ComicError("PDF 校验失败") }
        let prefix = client.source == .sample ? "Sample" : "JM"
        return try publish(temp, to: folder, name: "\(prefix)\(album.book.id)", suffix: "pdf")
    }
}
