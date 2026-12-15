import AppKit
import SwiftUI

/// 左に履歴の一覧、右に選択中の内容のプレビュー
struct ClipboardView: View {
    @ObservedObject var model: LauncherModel
    var onActivate: (Int) -> Void

    var body: some View {
        let now = Date()
        if model.clips.isEmpty {
            EmptyStateView(text: model.query.isEmpty ? "No clipboard history yet" : "No results")
        } else {
            HStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.clips.enumerated()), id: \.element.id) { i, item in
                                ClipRow(item: item, selected: i == model.selection, store: model.clipStore, now: now)
                                    .id(i)
                                    .contentShape(Rectangle())
                                    .onTapGesture { model.selection = i; onActivate(i) }
                            }
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                    }
                    .scrollIndicators(.never)
                    .id(model.generation)
                    .onChange(of: model.selection) { _, s in proxy.scrollTo(s) }
                }
                .frame(width: 300)
                Rectangle().fill(Theme.line).frame(width: 1)
                if model.clips.indices.contains(model.selection) {
                    ClipPreview(item: model.clips[model.selection], store: model.clipStore)
                } else {
                    Spacer()
                }
            }
        }
    }
}

/// 左にコピー元アプリのアイコン、右に経過時間。画像は行を高くしてサムネイルとサイズを出す
struct ClipRow: View {
    let item: ClipItem
    let selected: Bool
    let store: ClipboardStore
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            leadingIcon.frame(width: 20, height: 20)
            if item.kind == .image {
                thumbnail
            } else {
                Text(item.title).font(.system(size: 13)).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                Text(RelativeTime.short(since: item.lastCopiedAt, now: now))
                    .opacity(0.5)
                if item.kind == .image, let w = item.width, let h = item.height {
                    // 経過時間と見分けられるよう、サイズはフッターのキーと同じ面のバッジにする
                    Text(verbatim: "\(w) × \(h)") // Text の補間は 1,200 のように桁区切りを入れる
                        .opacity(0.7)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.keyFill))
                }
            }
            .font(.system(size: 11).monospacedDigit())
        }
        .padding(.horizontal, 10)
        .frame(height: item.kind == .image ? 76 : 36)
        .background(SelectionBackground(selected: selected, cornerRadius: 8))
    }

    /// ファイルはコピー元がほぼ Finder で見分けに使えないので、ファイル自身のアイコンを出す
    @ViewBuilder private var leadingIcon: some View {
        if item.kind == .file, let first = item.fileURLs.first {
            Image(nsImage: IconCache.shared.icon(path: first.path)).resizable()
        } else if let app = item.sourceApp, let icon = IconCache.shared.icon(bundleID: app) {
            Image(nsImage: icon).resizable()
        } else {
            Image(systemName: item.kind == .image ? "photo" : "doc.plaintext").opacity(0.55)
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if let url = store.imageURL(item), let img = ThumbnailCache.shared.image(url) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line, lineWidth: 1))
                .frame(maxWidth: 150, maxHeight: 60, alignment: .leading)
        } else {
            Text(item.title).font(.system(size: 13)).lineLimit(1)
        }
    }
}

struct ClipPreview: View {
    let item: ClipItem
    let store: ClipboardStore

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy/MM/dd HH:mm"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch item.kind {
                case .text:
                    ScrollView {
                        Text(String((item.text ?? "").prefix(20_000)))
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(14)
                    }
                case .image:
                    if let url = store.imageURL(item), let img = NSImage(contentsOf: url) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).padding(14)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        EmptyStateView(text: "Image file not found")
                    }
                case .file:
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(item.fileURLs, id: \.self) { url in
                                HStack(spacing: 8) {
                                    Image(nsImage: IconCache.shared.icon(path: url.path)).resizable().frame(width: 18, height: 18)
                                    Text(url.path).font(.system(size: 12)).lineLimit(2)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            Rectangle().fill(Theme.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 3) {
                meta("Type", item.kind == .text ? "Text" : item.kind == .image ? "Image" : "File")
                if item.kind == .image, let size = imageSize { meta("Size", size) }
                if let app = item.sourceApp { meta("Source", appName(app)) }
                meta("Copied", Self.dateFormatter.string(from: item.lastCopiedAt))
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
    }

    private func meta(_ k: String, _ v: String) -> some View {
        HStack {
            Text(k).opacity(0.5)
            Spacer()
            Text(v).lineLimit(1)
        }
        .font(.system(size: 11))
    }

    /// 「582 × 504 · 78 KB」
    private var imageSize: String? {
        var parts: [String] = []
        if let w = item.width, let h = item.height { parts.append("\(w) × \(h)") }
        if let url = store.imageURL(item),
           let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber {
            parts.append(ByteCountFormatter.string(fromByteCount: bytes.int64Value, countStyle: .file))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func appName(_ bundleID: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
}

/// 一覧用の縮小画像。元画像を毎回読み込むと重いので URL 単位でキャッシュする
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSURL, NSImage>()

    func image(_ url: URL) -> NSImage? {
        if let img = cache.object(forKey: url as NSURL) { return img }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 300, // 行の 150pt 幅を Retina で粗くしない
              ] as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: .zero)
        cache.setObject(img, forKey: url as NSURL)
        return img
    }
}
