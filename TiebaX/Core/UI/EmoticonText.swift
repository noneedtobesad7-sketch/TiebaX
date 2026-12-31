import SwiftUI
import UIKit

struct EmoticonText: View {
    let text: String
    var font: Font = .system(size: 16)
    var pointSize: CGFloat = 16
    var color: Color = .primary
    var lineLimit: Int? = nil

    @State private var images: [String: UIImage] = [:]

    var body: some View {
        composed
            .font(font)
            .foregroundStyle(color)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .task(id: text) { await loadImages() }
            .accessibilityLabel(text)
    }

    private var composed: Text {
        let pieces = EmoticonParser.pieces(in: text)
        return pieces.reduce(Text("")) { partial, piece in
            switch piece {
            case .text(let value):
                return partial + Text(value)
            case .emoticon(let id, let fallback):
                if let image = images[id] ?? EmoticonCatalog.bundledImage(id: id) {
                    let side = pointSize * 1.2
                    let scaled = Self.scaled(image, side: side)
                    return partial + Text(Image(uiImage: scaled)).baselineOffset(-pointSize * 0.15)
                }
                return partial + Text(fallback)
            }
        }
    }

    private func loadImages() async {
        var next = images
        for piece in EmoticonParser.pieces(in: text) {
            guard case .emoticon(let id, _) = piece, next[id] == nil else { continue }
            if let bundled = EmoticonCatalog.bundledImage(id: id) {
                next[id] = bundled
                continue
            }
            for url in EmoticonCatalog.remoteURLs(for: id) {
                if let image = await ImageStore.shared.image(for: url, maxPixel: 96) {
                    next[id] = image
                    break
                }
            }
        }
        images = next
    }

    private static func scaled(_ image: UIImage, side: CGFloat) -> UIImage {
        let size = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
