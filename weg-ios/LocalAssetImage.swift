import SwiftUI
import UIKit

struct LocalAssetImage: View {
    let url: URL?
    let fit: Bool
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.secondary.opacity(0.12)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fit ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else if failed {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .task(id: url) {
            image = nil
            failed = false
            guard let url else {
                failed = true
                return
            }
            let loadedImage = await Task.detached(priority: .utility) {
                UIImage(contentsOfFile: url.path)
            }.value
            image = loadedImage
            failed = loadedImage == nil
        }
    }
}

#if DEBUG
#Preview("Equipment image") {
    CatalogPreview { catalog in
        if let entry = catalog.entries.first(where: { $0.imagePath != nil }),
           let url = try? catalog.assetURL(for: entry.imagePath) {
            LocalAssetImage(url: url, fit: true)
                .frame(height: 220)
                .padding()
        } else {
            ContentUnavailableView("No equipment image", systemImage: "photo")
        }
    }
}

#Preview("Missing image") {
    LocalAssetImage(url: nil, fit: true)
        .frame(height: 220)
        .padding()
}
#endif
