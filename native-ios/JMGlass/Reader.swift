import SwiftUI

struct Reader: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @AppStorage("vertical") private var vertical = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let album: Album
    @State private var chapter: Chapter
    @State private var index: Int
    @State private var pages = [Page]()
    @State private var controls = true
    @State private var busy = false
    @State private var notice: String?
    @State private var failure: String?
    @State private var retry = 0

    init(album: Album, chapter: Chapter, page: Int) {
        self.album = album
        _chapter = State(initialValue: chapter)
        _index = State(initialValue: page)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let failure {
                Retry(message: failure) { retry += 1 }
            } else if pages.isEmpty {
                ProgressView("载入章节…")
            } else {
                canvas
                    .id(chapter.id)
                    .onChange(of: index, initial: true) {
                        if pages.indices.contains(index) { library.remember(album.book, chapter, page: index) }
                    }
            }
            if controls {
                VStack(spacing: 10) {
                    header
                    Spacer()
                    if let notice {
                        Text(notice).font(.callout).padding().glassEffect(in: .rect(cornerRadius: 16))
                            .accessibilityAddTraits(.isStaticText)
                    }
                    if !pages.isEmpty { footer }
                }.padding(.horizontal).padding(.vertical, 8)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(!controls)
        .persistentSystemOverlays(controls ? .automatic : .hidden)
        .task(id: "\(chapter.id)-\(retry)") {
            failure = nil
            do {
                let loaded = try await library.client.pages(chapter)
                try Task.checkCancellation()
                index = max(0, min(index, loaded.count - 1))
                pages = loaded
            } catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
        .task(id: notice) {
            guard notice != nil else { return }
            do { try await Task.sleep(for: .seconds(3)); notice = nil } catch {}
        }
    }

    @ViewBuilder private var canvas: some View {
        if vertical {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(pages, id: \.index) { page in
                        ReaderPage(page: page, zoomable: false, toggle: toggle)
                            .id(page.index)
                    }
                }.scrollTargetLayout()
            }
            .scrollPosition(id: Binding<Int?>(get: { index }, set: { value in
                if let value, pages.indices.contains(value) { index = value }
            }), anchor: .center)
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, controls ? 110 : 0, for: .scrollContent)
        } else {
            TabView(selection: $index) {
                ForEach(pages, id: \.index) { page in
                    ReaderPage(page: page, zoomable: true, toggle: toggle).tag(page.index)
                }
            }.tabViewStyle(.page(indexDisplayMode: .never))
        }
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { controls.toggle() }
    }

    private var header: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 10) {
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
                Menu {
                    ForEach(album.chapters) { part in
                        Button { select(part) } label: {
                            if chapter == part { Label(part.title, systemImage: "checkmark") }
                            else { Text(part.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(chapter.title).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption)
                    }.font(.headline).padding(.horizontal, 14).frame(height: 46).glassEffect(.regular.interactive())
                }
                Spacer()
                Button(vertical ? "左右翻页" : "上下滚动", systemImage: vertical ? "rectangle.split.2x1" : "rectangle.split.1x2") {
                    vertical.toggle()
                }.labelStyle(.iconOnly).buttonStyle(.glass).controlSize(.large)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 2) {
            if pages.count > 1 {
                Slider(value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()) }),
                       in: 0...Double(pages.count - 1), step: 1)
                    .accessibilityLabel("页码")
                    .accessibilityValue("\(index + 1) / \(pages.count)")
            }
            HStack {
                Button("上一页", systemImage: "chevron.left") { advance(-1) }
                    .disabled(index == 0 && chapter == album.chapters.first)
                Spacer()
                Text("\(index + 1) / \(pages.count)").monospacedDigit().font(.subheadline.bold())
                Spacer()
                if busy { ProgressView().frame(width: 44, height: 44) }
                else {
                    Button("保存当前页为 PNG", systemImage: "square.and.arrow.down") {
                        guard pages.indices.contains(index) else { return }
                        let page = pages[index]
                        busy = true
                        Task { await save(page) }
                    }
                }
                Button("下一页", systemImage: "chevron.right") { advance(1) }
                    .disabled(index == pages.count - 1 && chapter == album.chapters.last)
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
            .font(.title3).tint(.white).controlSize(.large)
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .frame(maxWidth: 580)
        .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    private func select(_ part: Chapter, at target: Int = 0) {
        if part == chapter { return }
        pages = []
        index = target
        chapter = part
    }

    private func advance(_ delta: Int) {
        if pages.indices.contains(index + delta) { index += delta; return }
        guard let current = album.chapters.firstIndex(of: chapter), album.chapters.indices.contains(current + delta) else { return }
        select(album.chapters[current + delta], at: delta > 0 ? 0 : Int.max)
    }

    private func save(_ page: Page) async {
        defer { busy = false }
        do {
            let image = try await library.client.image(page)
            let url = try await Files.shared.save(image, page: page, source: library.client.source)
            notice = "已保存  Pictures/\(url.lastPathComponent)"
        } catch { notice = error.localizedDescription }
        controls = true
    }
}

private struct ReaderPage: View {
    @Environment(Library.self) private var library
    let page: Page
    let zoomable: Bool
    let toggle: () -> Void
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        Group {
            if let image {
                if zoomable { ZoomPage(image: image, tapped: toggle) }
                else { Image(uiImage: image).resizable().scaledToFit().onTapGesture(perform: toggle) }
            } else {
                Color.black.aspectRatio(0.75, contentMode: .fit)
                    .onTapGesture(perform: toggle)
                    .overlay {
                        if failed {
                            Button("重新加载第 \(page.index + 1) 页") { retry += 1 }.buttonStyle(.glass)
                        } else { ProgressView() }
                    }
            }
        }
        .accessibilityLabel("第 \(page.index + 1) 页")
        .task(id: retry) {
            failed = false
            do {
                let loaded = try await library.client.image(page)
                try Task.checkCancellation()
                image = loaded
            } catch { failed = !Task.isCancelled }
        }
        .onDisappear { image = nil }
    }
}

struct ZoomPage: UIViewRepresentable {
    let image: UIImage
    let tapped: () -> Void

    func makeUIView(context: Context) -> ZoomScroll {
        ZoomScroll(frame: .zero)
    }

    func updateUIView(_ scroll: ZoomScroll, context: Context) {
        scroll.tapped = tapped
        if scroll.picture.image !== image {
            scroll.setZoomScale(1, animated: false)
            scroll.picture.image = image
            scroll.setNeedsLayout()
        }
    }

    final class ZoomScroll: UIScrollView, UIScrollViewDelegate {
        let picture = UIImageView()
        var tapped: (() -> Void)?
        private var previous = CGSize.zero

        override init(frame: CGRect) {
            super.init(frame: frame)
            delegate = self
            maximumZoomScale = 5
            contentInsetAdjustmentBehavior = .never
            showsVerticalScrollIndicator = false
            showsHorizontalScrollIndicator = false
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            let single = UITapGestureRecognizer(target: self, action: #selector(singleTap))
            let double = UITapGestureRecognizer(target: self, action: #selector(doubleTap(_:)))
            double.numberOfTapsRequired = 2
            single.require(toFail: double)
            addGestureRecognizer(single)
            addGestureRecognizer(double)
        }

        required init?(coder: NSCoder) { return nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard previous != bounds.size else { return }
            previous = bounds.size
            zoomScale = 1
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }
        @objc private func singleTap() { tapped?() }
        @objc private func doubleTap(_ recognizer: UITapGestureRecognizer) {
            if zoomScale > 1 { setZoomScale(1, animated: true); return }
            let point = recognizer.location(in: picture)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}
