import AVKit
import ImageIO
import Photos
import SwiftUI
import UIKit

struct MediaSession: Identifiable {
    let id = UUID()
    var items: [MediaItem]
    var index: Int
    var archiveID: String? = nil
}

struct MediaViewer: View {
    let session: MediaSession
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var chrome: AppChrome
    @State private var index: Int
    @State private var dragOffset: CGFloat = 0
    @State private var saveMessage: String?

    init(session: MediaSession) {
        self.session = session
        _index = State(initialValue: min(max(session.index, 0), max(session.items.count - 1, 0)))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Color.clear
                .onAppear { chrome.mediaOpen = true }
                .onDisappear { chrome.mediaOpen = false }
            if session.items.isEmpty {
                Text("没有可查看的媒体").foregroundStyle(.white)
            } else {
                TabView(selection: $index) {
                    ForEach(Array(session.items.enumerated()), id: \.offset) { offset, item in
                        mediaPage(item)
                            .tag(offset)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: session.items.count > 1 ? .automatic : .never))
            }

            VStack {
                HStack {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(.white)
                    Spacer()
                    Text(session.items.isEmpty ? "" : "\(index + 1)/\(session.items.count)")
                        .foregroundStyle(.white)
                    Spacer()
                    Button("保存") { Task { await saveCurrent() } }
                        .foregroundStyle(.white)
                }
                .padding()
                Spacer()
                if let saveMessage {
                    Text(saveMessage)
                        .font(.caption)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .clipShape(Capsule())
                        .padding(.bottom, 24)
                }
            }
        }
        .offset(y: dragOffset)
        .gesture(
            DragGesture().onChanged { value in
                if value.translation.height > 0 { dragOffset = value.translation.height }
            }.onEnded { value in
                if value.translation.height > 120 { dismiss() }
                else { withAnimation(.spring) { dragOffset = 0 } }
            }
        )
        .statusBarHidden(true)
    }

    @ViewBuilder
    private func mediaPage(_ item: MediaItem) -> some View {
        if item.kind == .video, let url = resolvedURL(item.videoURL.isEmpty ? item.originalURL : item.videoURL) {
            VideoPlayer(player: AVPlayer(url: MediaCache.localFile(for: url) ?? url))
                .ignoresSafeArea()
                .task { await MediaCache.prefetch(url) }
        } else if item.isLongImage {
            LongImageView(url: resolvedURL(item.originalURL))
        } else {
            ZoomableImageView(url: resolvedURL(item.originalURL.isEmpty ? item.thumbnailURL : item.originalURL), animated: item.kind == .gif || item.originalURL.lowercased().contains("webp"))
        }
    }

    private func resolvedURL(_ remote: String) -> URL? {
        if let archiveID = session.archiveID,
           let local = ArchiveStore.shared.localFile(threadID: archiveID, remote: remote) {
            return local
        }
        return TiebaURL.make(remote)
    }

    private func saveCurrent() async {
        guard session.items.indices.contains(index) else { return }
        let item = session.items[index]
        let remote = item.kind == .video ? (item.videoURL.isEmpty ? item.originalURL : item.videoURL) : item.originalURL
        guard let url = resolvedURL(remote) else {
            saveMessage = "没有可保存的地址"
            return
        }
        do {
            let data: Data
            if url.isFileURL {
                data = try Data(contentsOf: url)
            } else {
                data = try await TiebaClient.shared.download(url)
            }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                saveMessage = "没有相册写入权限"
                return
            }
            if item.kind == .video {
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
                try data.write(to: temp)
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: temp)
                }
            } else if let image = UIImage(data: data) {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
            } else {
                saveMessage = "无法解码这张图片"
                return
            }
            saveMessage = "已保存到相册"
        } catch {
            saveMessage = "保存失败"
        }
    }
}

struct ZoomableImageView: View {
    let url: URL?
    var animated: Bool
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1

    var body: some View {
        Group {
            if animated {
                AnimatedImageView(url: url)
            } else {
                RemoteOrLocalImage(url: url)
            }
        }
        .scaleEffect(scale)
        .gesture(
            MagnificationGesture().onChanged { value in
                scale = min(max(lastScale * value, 1), 5)
            }.onEnded { _ in
                lastScale = scale
            }
        )
        .onTapGesture(count: 2) {
            withAnimation(.spring) {
                if scale > 1.1 {
                    scale = 1
                    lastScale = 1
                } else {
                    scale = 2.5
                    lastScale = 2.5
                }
            }
        }
    }
}

struct LongImageView: View {
    let url: URL?
    var body: some View {
        ScrollView {
            RemoteOrLocalImage(url: url)
                .scaledToFit()
        }
    }
}

struct RemoteOrLocalImage: View {
    let url: URL?
    var body: some View {
        if let url, url.isFileURL, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFit()
        } else {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFit()
                case .failure:
                    Text("图片加载失败").foregroundStyle(.white)
                default:
                    ProgressView().tint(.white)
                }
            }
        }
    }
}

struct AnimatedImageView: UIViewRepresentable {
    let url: URL?

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        guard let url else { return }
        Task {
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = try? await TiebaClient.shared.download(url)
            }
            guard let data, let image = AnimatedImageDecoder.image(from: data) else { return }
            await MainActor.run { uiView.image = image }
        }
    }
}

enum AnimatedImageDecoder {
    static func image(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(data: data) }
        var images: [UIImage] = []
        var duration: Double = 0
        for index in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            images.append(UIImage(cgImage: cg))
            duration += frameDuration(source: source, index: index)
        }
        guard !images.isEmpty else { return UIImage(data: data) }
        return UIImage.animatedImage(with: images, duration: max(duration, 0.1))
    }

    private static func frameDuration(source: CGImageSource, index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let webp = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
        let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
            ?? (webp?[kCGImagePropertyWebPUnclampedDelayTime] as? Double)
            ?? (webp?[kCGImagePropertyWebPDelayTime] as? Double)
            ?? 0.1
        return delay < 0.02 ? 0.1 : delay
    }
}
