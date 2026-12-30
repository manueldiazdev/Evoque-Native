import SwiftUI
import ImageIO

/// Decodes a display-sized thumbnail off the main thread, including EXIF orientation.
struct DiaryPhotoView: View {
    let entry: DiaryEntry
    let maxPixelSize: Int
    var contentMode: ContentMode = .fill
    var revealBlurredPhoto = false

    @State private var image: CGImage?
    @State private var loading = true

    var body: some View {
        GeometryReader { bounds in
            ZStack {
                Color(uiColor: .secondarySystemFill)
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .blur(radius: entry.isBlurred && !revealBlurredPhoto ? 25 : 0)
                } else if loading {
                    ProgressView()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Photo unavailable")
                }
            }
            .frame(width: bounds.size.width, height: bounds.size.height)
            .clipped()
        }
        .task(id: entry.photoURL) {
            image = nil
            loading = true
            let url = entry.photoURL
            let size = maxPixelSize
            let thumbnail = await Task.detached(priority: .userInitiated) {
                Self.thumbnail(at: url, maxPixelSize: size)
            }.value
            guard !Task.isCancelled else { return }
            image = thumbnail
            loading = false
        }
    }

    nonisolated private static func thumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
