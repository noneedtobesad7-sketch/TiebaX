import CryptoKit
import ImageIO
import SwiftUI
import UIKit

struct RemoteImage: View {
    let url: URL?
    var fallbacks: [URL] = []
    var contentMode: ContentMode = .fill
    var maxPixel: CGFloat = 1200
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder.overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: cacheKey) {
            image = await ImageStore.shared.image(for: urls, maxPixel: maxPixel)
        }
    }

    private var urls: [URL] {
        var list: [URL] = []
        if let url { list.append(url) }
        for item in fallbacks where !list.contains(item) { list.append(item) }
        return list
    }

    private var cacheKey: String {
        urls.map(\.absoluteString).joined(separator: "|")
    }

    private var placeholder: some View {
        Rectangle().fill(Color(.tertiarySystemFill))
    }
}

actor ImageStore {
    static let shared = ImageStore()
    private let cache = NSCache<NSString, UIImage>()

    /// Baidu returns this 238×238 JPEG when a signed CDN URL is rewritten or hotlink checks fail.
    static let placeholderSHA256 = "78218b516cc5d41a1db52298020263c0df2978511bbaa5dda7004a226231c3d5"
    static let missingSHA256 = "09e8d9ad19155d16008b14de50f9b6322f5e51fc94d1063dee3c4b1d4865067d"

    func image(for url: URL?, maxPixel: CGFloat) async -> UIImage? {
        await image(for: url.map { [$0] } ?? [], maxPixel: maxPixel)
    }

    func image(for urls: [URL], maxPixel: CGFloat) async -> UIImage? {
        for url in urls {
            let key = "\(url.absoluteString)|\(Int(maxPixel))" as NSString
            if let cached = cache.object(forKey: key) { return cached }
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else if let cached = MediaCache.data(for: url) {
                data = cached
            } else {
                data = try? await TiebaClient.shared.download(url)
                if let data, !Self.isPlaceholder(data) {
                    MediaCache.store(data, for: url)
                }
            }
            guard let data, !Self.isPlaceholder(data), let decoded = Self.downsample(data, maxPixel: maxPixel) else { continue }
            cache.setObject(decoded, forKey: key)
            return decoded
        }
        return nil
    }

    func clearMemory() {
        cache.removeAllObjects()
    }

    nonisolated static func isPlaceholder(_ data: Data) -> Bool {
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return digest == placeholderSHA256 || digest == missingSHA256
    }

    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else {
            return UIImage(data: data)
        }
        let downsample: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixel, 1)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsample as CFDictionary) else {
            return UIImage(data: data)
        }
        return UIImage(cgImage: cgImage)
    }
}

struct AvatarView: View {
    let user: TiebaUser
    var size: CGFloat = 40

    var body: some View {
        RemoteImage(url: user.portraitURL)
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color(.separator), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

struct InlineErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重试", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }
}

struct EmptyStateView: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

struct MediaGrid: View {
    let items: [MediaItem]
    var opensOnTap: Bool = true
    var onOpen: (Int) -> Void

    var body: some View {
        let shown = Array(items.prefix(4))
        grid(shown)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .padding(4)
    }

    @ViewBuilder
    private func grid(_ shown: [MediaItem]) -> some View {
        if shown.count == 1, let item = shown.first {
            let ratio = displayRatio(item)
            Color.clear
                .aspectRatio(1 / ratio, contentMode: .fit)
                .overlay {
                    GeometryReader { proxy in
                        MediaThumb(
                            item: item,
                            width: proxy.size.width,
                            height: proxy.size.height,
                            cropTop: item.isLongImage,
                            opensOnTap: opensOnTap
                        ) { onOpen(0) }
                    }
                }
                .frame(maxWidth: .infinity)
        } else if shown.count == 3 {
            HStack(spacing: 2) {
                fixedCell(shown[0], index: 0, height: 196)
                VStack(spacing: 2) {
                    fixedCell(shown[1], index: 1, height: 97)
                    fixedCell(shown[2], index: 2, height: 97)
                }
            }
            .frame(height: 196)
            .frame(maxWidth: .infinity)
        } else {
            let rows = stride(from: 0, to: shown.count, by: 2).map { start in
                Array(shown[start..<min(start + 2, shown.count)])
            }
            VStack(spacing: 2) {
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 2) {
                        ForEach(Array(row.enumerated()), id: \.offset) { column, item in
                            fixedCell(item, index: rowIndex * 2 + column, height: 132)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func displayRatio(_ item: MediaItem) -> CGFloat {
        let raw = CGFloat(item.heightOverWidth ?? 0.75)
        if item.isLongImage { return 1.2 }
        return min(max(raw, 0.5), 1.2)
    }

    private func fixedCell(_ item: MediaItem, index: Int, height: CGFloat) -> some View {
        GeometryReader { proxy in
                            MediaThumb(
                                item: item,
                                width: proxy.size.width,
                                height: height,
                                cropTop: item.isLongImage,
                                opensOnTap: opensOnTap
                            ) { onOpen(index) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
    }
}

struct MediaThumb: View {
    let item: MediaItem
    var width: CGFloat
    var height: CGFloat
    var cropTop: Bool
    var opensOnTap: Bool = true
    var onOpen: () -> Void

    var body: some View {
        thumb
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .onTapGesture {
                if opensOnTap { onOpen() }
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier(opensOnTap ? "mediaThumb" : "timelineMedia")
            .accessibilityAction { if opensOnTap { onOpen() } }
    }

    private var thumb: some View {
        ZStack(alignment: cropTop ? .top : .center) {
                RemoteImage(
                    url: listURLs.first,
                    fallbacks: Array(listURLs.dropFirst()),
                    maxPixel: max(width, height) * UIScreen.main.scale
                )
                .frame(width: width, height: height, alignment: cropTop ? .top : .center)
                .clipped()
                badges
            }
            .frame(width: width, height: height)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
    }

    private var listURLs: [URL] {
        TiebaURL.listImageCandidates(thumbnail: item.thumbnailURL, original: item.originalURL)
    }

    @ViewBuilder
    private var badges: some View {
        HStack(spacing: 6) {
            if item.kind == .video {
                Image(systemName: "play.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.55))
                    .clipShape(Circle())
            } else if item.kind == .gif {
                badge("GIF")
            }
            if item.isLongImage || cropTop {
                badge("长图")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.black.opacity(0.7))
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

struct QuoteCard: View {
    let quote: QuoteOrigin
    @State private var openOriginal = false

    var body: some View {
        Button {
            openOriginal = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !quote.authorName.isEmpty {
                        Text(quote.authorName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    if !quote.forumName.isEmpty {
                        Text(quote.forumName.hasSuffix("吧") ? quote.forumName : quote.forumName + "吧")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Text(quote.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                if !quote.excerpt.isEmpty, quote.excerpt != quote.title {
                    EmoticonText(text: quote.excerpt, font: .system(size: 14), pointSize: 14, lineLimit: 3)
                }
                if let url = URL(string: quote.imageURL), !quote.imageURL.isEmpty {
                    RemoteImage(url: url, maxPixel: 700)
                        .frame(maxWidth: .infinity)
                        .frame(height: 132)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.12), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("quoteCard")
        .navigationDestination(isPresented: $openOriginal) {
            ThreadView(threadID: quote.tid, preview: nil)
        }
    }
}

struct ForumNameLink: View {
    let name: String
    var font: Font = .system(size: 14)
    var pill: Bool = false

    var body: some View {
        if !name.isEmpty {
            NavigationLink {
                ForumView(name: name)
            } label: {
                Text(name.hasSuffix("吧") ? name : name + "吧")
                    .font(font)
                    .foregroundStyle(pill ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, pill ? 10 : 0)
                    .padding(.vertical, pill ? 4 : 0)
                    .background {
                        if pill {
                            Capsule().fill(Color.primary.opacity(0.08))
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("forumLink")
        }
    }
}

struct FavoriteButton: View {
    let thread: ThreadSummary
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var archives: ArchiveStore
    @State private var confirmDelete = false
    @State private var optimisticSaved: Bool?
    @State private var saving = false
    @State private var toast = ""

    private var saved: Bool { optimisticSaved ?? archives.isArchived(thread.id) }

    var body: some View {
        Button {
            if saved {
                confirmDelete = true
            } else {
                optimisticSaved = true
                saving = true
                Task {
                    let ok = await archives.archive(threadID: thread.id, api: model.api, fallbackForum: thread.forumName, fallbackTitle: thread.title)
                    saving = false
                    if ok {
                        optimisticSaved = nil
                    } else {
                        optimisticSaved = false
                        toast = "收藏失败"
                    }
                }
            }
        } label: {
            Image(systemName: saved ? "bookmark.fill" : "bookmark")
                .font(.system(size: 14))
                .foregroundStyle(saved ? Color(red: 0.11, green: 0.61, blue: 0.94) : Color.secondary)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .disabled(saving)
        .accessibilityLabel(saved ? "取消收藏" : "收藏")
        .accessibilityIdentifier("favoriteButton")
        .confirmationDialog("取消收藏会删除本机离线存档", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除收藏", role: .destructive) {
                optimisticSaved = false
                archives.delete(threadID: thread.id)
            }
            Button("保留", role: .cancel) {}
        }
        .alert("收藏", isPresented: Binding(get: { !toast.isEmpty }, set: { if !$0 { toast = "" } })) {
            Button("好", role: .cancel) { toast = "" }
        } message: {
            Text(toast)
        }
    }
}

struct ThreadActionRow: View {
    let thread: ThreadSummary
    @EnvironmentObject private var account: AccountStore
    @EnvironmentObject private var model: AppModel
    @State private var liked = false
    @State private var likeCount = 0
    @State private var showLogin = false
    @State private var likeMessage = ""
    @State private var showComposer = false

    var body: some View {
        HStack(spacing: 0) {
            actionButton(systemImage: "bubble.left", text: compact(thread.replyCount)) {
                showComposer = true
            }
            .accessibilityLabel("评论")
            .accessibilityIdentifier("replyAction")
            Spacer(minLength: 0)
            actionLabel(systemImage: "arrow.2.squarepath", text: compact(thread.shareCount))
                .accessibilityLabel("转发 \(thread.shareCount)")
                .accessibilityIdentifier("repostAction")
            Spacer(minLength: 0)
            Button {
                Task { await toggleLike() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                    Text(compact(likeCount))
                }
                .font(.system(size: 13))
                .foregroundStyle(liked ? Color(red: 0.98, green: 0.14, blue: 0.36) : Color.secondary)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(liked ? "取消点赞" : "点赞")
            .accessibilityIdentifier("likeButton")
            Spacer(minLength: 0)
            FavoriteButton(thread: thread)
            Spacer(minLength: 0)
            ShareLink(item: URL(string: "https://tieba.baidu.com/p/\(thread.id)")!) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("分享")
        }
        .padding(.top, 6)
        .onAppear {
            liked = thread.hasAgreed || LikeStore.shared.isLiked(thread.id)
            likeCount = thread.likeCount
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .fullScreenCover(isPresented: $showComposer) {
            ReplyComposerView(thread: thread)
        }
        .alert("点赞", isPresented: Binding(get: { !likeMessage.isEmpty }, set: { if !$0 { likeMessage = "" } })) {
            Button("好", role: .cancel) { likeMessage = "" }
        } message: {
            Text(likeMessage)
        }
    }

    private func actionButton(systemImage: String, text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(systemImage: systemImage, text: text)
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    private func actionLabel(systemImage: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.system(size: 13))
        .foregroundStyle(.secondary)
    }

    private func toggleLike() async {
        guard account.isLoggedIn else {
            showLogin = true
            return
        }
        let next = !liked
        let previousLiked = liked
        let previousCount = likeCount
        liked = next
        likeCount = max(0, likeCount + (next ? 1 : -1))
        LikeStore.shared.setLiked(thread.id, liked: next)
        do {
            let tbs = try await model.api.loginProfile().tbs
            try await model.api.agreeThread(threadID: thread.id, postID: thread.postID, agree: next, tbs: tbs)
        } catch {
            liked = previousLiked
            likeCount = previousCount
            LikeStore.shared.setLiked(thread.id, liked: previousLiked)
            likeMessage = error.localizedDescription
        }
    }

    private func compact(_ value: Int) -> String {
        CountFormat.short(value)
    }
}

enum CountFormat {
    static func short(_ value: Int) -> String {
        if value >= 100_000_000 {
            return trim(Double(value) / 100_000_000) + "亿"
        }
        if value >= 10_000 {
            return trim(Double(value) / 10_000) + "万"
        }
        return "\(value)"
    }

    static func social(_ value: Int) -> String {
        if value >= 1_000_000 {
            return trim(Double(value) / 1_000_000) + "m"
        }
        if value >= 1_000 {
            return trim(Double(value) / 1_000) + "k"
        }
        return "\(value)"
    }

    private static func trim(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.05 { return "\(Int(value.rounded()))" }
        return String(format: "%.1f", value)
    }
}

@MainActor
final class LikeStore {
    static let shared = LikeStore()
    private let key = "tiebax.liked.threads"
    private var ids: Set<String>

    init() {
        ids = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    }

    func isLiked(_ id: String) -> Bool { ids.contains(id) }

    func setLiked(_ id: String, liked: Bool) {
        if liked { ids.insert(id) } else { ids.remove(id) }
        UserDefaults.standard.set(Array(ids), forKey: key)
    }
}

struct ThreadCard: View {
    let thread: ThreadSummary
    var onOpenMedia: (([MediaItem], Int) -> Void)?
    @EnvironmentObject private var blocks: BlocklistStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NavigationLink {
                UserView(uid: thread.author.id, fallback: thread.author)
            } label: {
                AvatarView(user: thread.author)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(thread.author.shownName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    ForumNameLink(name: thread.forumName, font: .caption)
                    Spacer(minLength: 0)
                    Text(RelativeTime.string(thread.createdAt))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(thread.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if !thread.previewText.isEmpty, thread.previewText != thread.title {
                    EmoticonText(text: thread.previewText, font: .subheadline, pointSize: 15, color: .secondary, lineLimit: 4)
                }
                if !thread.media.isEmpty {
                    MediaGrid(items: thread.media, opensOnTap: true) { index in
                        onOpenMedia?(thread.media, index)
                    }
                    .padding(.vertical, 8)
                }
                ThreadActionRow(thread: thread)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .contextMenu {
            Button("屏蔽作者", role: .destructive) {
                blocks.addUser(id: thread.author.id, name: thread.author.shownName)
            }
            if !thread.forumName.isEmpty {
                Button("屏蔽此吧", role: .destructive) {
                    blocks.addForum(thread.forumName)
                }
            }
        }
    }
}

enum RelativeTime {
    static func string(_ timestamp: TimeInterval) -> String {
        guard timestamp > 0 else { return "" }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "刚刚" }
        if seconds < 3600 { return "\(Int(seconds / 60))分钟" }
        if seconds < 86400 { return "\(Int(seconds / 3600))小时" }
        if seconds < 86400 * 7 { return "\(Int(seconds / 86400))天" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }
}

enum SavedTime {
    static let unknownLabel = "早于此版本"

    static func phrase(prefix: String, timestamp: TimeInterval, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard timestamp > 0 else { return unknownLabel }
        return "\(prefix) \(clock(timestamp, now: now, calendar: calendar))"
    }

    static func clock(_ timestamp: TimeInterval, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard timestamp > 0 else { return unknownLabel }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let seconds = now.timeIntervalSince(date)
        if seconds >= 0, seconds < 60 { return "刚刚" }
        if seconds >= 0, seconds < 3600 { return "\(Int(seconds / 60))分钟前" }
        let time = formatter("HH:mm", calendar: calendar).string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天 \(time)"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return "\(formatter("M月d日", calendar: calendar).string(from: date)) \(time)"
        }
        return "\(formatter("yyyy年M月d日", calendar: calendar).string(from: date)) \(time)"
    }

    static func dayTitle(_ timestamp: TimeInterval, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard timestamp > 0 else { return unknownLabel }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨天"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return formatter("M月d日", calendar: calendar).string(from: date)
        }
        return formatter("yyyy年M月d日", calendar: calendar).string(from: date)
    }

    static func dayKey(_ timestamp: TimeInterval, calendar: Calendar = .current) -> String {
        guard timestamp > 0 else { return unknownLabel }
        let date = Date(timeIntervalSince1970: timestamp > 10_000_000_000 ? timestamp / 1000 : timestamp)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    private static func formatter(_ format: String, calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter
    }
}

struct ByteFormat {
    static func string(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
