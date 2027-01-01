import SwiftUI
import UIKit

enum ContentRuns {
    enum Run: Equatable {
        case inline(String)
        case media(StoredBlock)
    }

    /// Consecutive text, emoticon tokens, and links stay in one inline run.
    /// Only images and videos start a new block.
    static func runs(from blocks: [StoredBlock]) -> [Run] {
        var result: [Run] = []
        var inline = ""
        func flush() {
            guard !inline.isEmpty else { return }
            result.append(.inline(inline))
            inline = ""
        }
        for block in blocks {
            if block.kind == "image" || block.kind == "video" {
                flush()
                result.append(.media(block))
            } else {
                inline += block.text
            }
        }
        flush()
        return result
    }
}

enum EmoticonLayout {
    static let imageScale: CGFloat = 1.2

    static func attributedString(
        text: String,
        pointSize: CGFloat,
        color: UIColor,
        images: [String: UIImage]
    ) -> NSAttributedString {
        let font = UIFont.systemFont(ofSize: pointSize)
        let result = NSMutableAttributedString()
        let side = pointSize * imageScale
        let textAttributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        for piece in EmoticonParser.pieces(in: text) {
            switch piece {
            case .text(let value):
                result.append(NSAttributedString(string: value, attributes: textAttributes))
            case .emoticon(let id, let fallback):
                if let image = images[id] ?? EmoticonCatalog.bundledImage(id: id) {
                    let attachment = NSTextAttachment()
                    attachment.image = image
                    attachment.bounds = CGRect(x: 0, y: font.descender, width: side, height: side)
                    let attached = NSMutableAttributedString(attachment: attachment)
                    attached.addAttributes(textAttributes, range: NSRange(location: 0, length: attached.length))
                    result.append(attached)
                } else {
                    result.append(NSAttributedString(string: fallback, attributes: textAttributes))
                }
            }
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.lineSpacing = 1
        if result.length > 0 {
            result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        }
        return result
    }

    static func attachmentCount(in attributed: NSAttributedString) -> Int {
        var count = 0
        attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: attributed.length)) { value, _, _ in
            if value is NSTextAttachment { count += 1 }
        }
        return count
    }

    static func measuredHeight(text: String, pointSize: CGFloat, width: CGFloat, images: [String: UIImage] = [:]) -> CGFloat {
        let attributed = attributedString(text: text, pointSize: pointSize, color: .label, images: images)
        let bounds = attributed.boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return ceil(bounds.height)
    }

    static func plainLineHeight(pointSize: CGFloat, width: CGFloat) -> CGFloat {
        measuredHeight(text: "字", pointSize: pointSize, width: width)
    }
}

enum EmoticonRenderCache {
    private static let lock = NSLock()
    private static var storage: [String: NSAttributedString] = [:]

    static func attributed(text: String, pointSize: CGFloat, color: UIColor, images: [String: UIImage]) -> NSAttributedString {
        let key = cacheKey(text: text, pointSize: pointSize, color: color, images: images)
        lock.lock()
        if let cached = storage[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()
        let built = EmoticonLayout.attributedString(text: text, pointSize: pointSize, color: color, images: images)
        lock.lock()
        if storage.count > 400 { storage.removeAll(keepingCapacity: true) }
        storage[key] = built
        lock.unlock()
        return built
    }

    private static func cacheKey(text: String, pointSize: CGFloat, color: UIColor, images: [String: UIImage]) -> String {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let imageIDs = images.keys.sorted().joined(separator: ",")
        return "\(pointSize)|\(red),\(green),\(blue),\(alpha)|\(imageIDs)|\(text)"
    }
}

struct EmoticonText: View {
    let text: String
    var font: Font = .system(size: 16)
    var pointSize: CGFloat = 16
    var color: Color = .primary
    var lineLimit: Int? = nil

    @State private var images: [String: UIImage] = [:]

    var body: some View {
        EmoticonLabel(
            attributed: EmoticonRenderCache.attributed(
                text: text,
                pointSize: pointSize,
                color: UIColor(color),
                images: images
            ),
            lineLimit: lineLimit ?? 0
        )
        .fixedSize(horizontal: false, vertical: true)
        .task(id: text) { await loadImages() }
        .accessibilityLabel(text)
    }

    private func loadImages() async {
        var next = images
        var changed = false
        for piece in EmoticonParser.pieces(in: text) {
            guard case .emoticon(let id, _) = piece, next[id] == nil else { continue }
            if let bundled = EmoticonCatalog.bundledImage(id: id) {
                next[id] = bundled
                changed = true
                continue
            }
            for url in EmoticonCatalog.remoteURLs(for: id) {
                if let image = await ImageStore.shared.image(for: url, maxPixel: 96) {
                    next[id] = image
                    changed = true
                    break
                }
            }
        }
        if changed { images = next }
    }
}

private struct EmoticonLabel: UIViewRepresentable {
    var attributed: NSAttributedString
    var lineLimit: Int

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = lineLimit
        label.lineBreakMode = lineLimit == 1 ? .byTruncatingTail : .byWordWrapping
        label.backgroundColor = .clear
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .vertical)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.numberOfLines = lineLimit
        label.lineBreakMode = lineLimit == 1 ? .byTruncatingTail : .byWordWrapping
        if label.attributedText !== attributed {
            label.attributedText = attributed
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fitted.height))
    }
}
