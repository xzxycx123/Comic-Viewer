import Flutter
import UIKit

final class ComicPDFReader {
  // Keep parsing, drawing and PNG encoding off the UI thread. Only one bitmap
  // is live at a time, even when the reader prefetches several pages.
  private let queue = DispatchQueue(label: "jm_comic.pdf", qos: .userInitiated)
  private var current: (uri: String, document: CGPDFDocument)?

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    queue.async {
      let response = autoreleasepool { self.process(call) }
      DispatchQueue.main.async { result(response) }
    }
  }

  private func process(_ call: FlutterMethodCall) -> Any {
    if call.method == "close" {
      current = nil
      return true
    }
    guard let args = call.arguments as? [String: Any], let uri = args["uri"] as? String else {
      return FlutterError(code: "invalid_uri", message: "缺少 PDF 文件路径", details: nil)
    }
    switch call.method {
    case "open":
      current = nil
      // iOS can assign a new container UUID after an update. Resolve saved
      // filenames inside the current Documents/JMComics directory only.
      guard let saved = URL(string: uri), saved.isFileURL,
            saved.pathExtension.lowercased() == "pdf",
            saved.deletingLastPathComponent().lastPathComponent == "JMComics",
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
      else { return FlutterError(code: "invalid_uri", message: "无效的 PDF 路径", details: nil) }
      let url = documents.appendingPathComponent("JMComics").appendingPathComponent(saved.lastPathComponent)
      guard let document = CGPDFDocument(url as CFURL), document.numberOfPages > 0 else {
        return FlutterError(code: "open_failed", message: "PDF 已移走或无法读取", details: nil)
      }
      current = (uri, document)
      return ["pages": document.numberOfPages]
    case "render":
      guard let active = current, active.uri == uri,
            let index = args["index"] as? Int, index >= 0, index < active.document.numberOfPages,
            let width = args["width"] as? Int, width > 0,
            let page = active.document.page(at: index + 1),
            let data = render(page, width: width) else {
        return FlutterError(code: "render_failed", message: "无法渲染 PDF 页面", details: nil)
      }
      return FlutterStandardTypedData(bytes: data)
    default:
      return FlutterMethodNotImplemented
    }
  }

  private func render(_ page: CGPDFPage, width: Int) -> Data? {
    let bounds = page.getBoxRect(.cropBox)
    let rotated = page.rotationAngle % 180 != 0
    let w = rotated ? bounds.height : bounds.width
    let h = rotated ? bounds.width : bounds.height
    guard w.isFinite, h.isFinite, w > 0, h > 0 else { return nil }
    let scale = min(CGFloat(min(width, 1600)) / w, 4096 / h)
    guard scale.isFinite, scale > 0 else { return nil }
    let size = CGSize(width: max(1, (w * scale).rounded()), height: max(1, (h * scale).rounded()))
    let rect = CGRect(origin: .zero, size: size)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    format.preferredRange = .standard
    return UIGraphicsImageRenderer(size: size, format: format).pngData { renderer in
      let context = renderer.cgContext
      context.setFillColor(UIColor.white.cgColor)
      context.fill(rect)
      context.translateBy(x: 0, y: size.height)
      context.scaleBy(x: 1, y: -1)
      context.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
      context.drawPDFPage(page)
    }
  }
}
