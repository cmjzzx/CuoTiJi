import UIKit

/// 图片存放在 App 沙盒 Application Support/Images 下，数据库里只存文件名。
enum ImageStore {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    @discardableResult
    static func save(_ image: UIImage, quality: CGFloat = 0.85) throws -> String {
        let name = UUID().uuidString + ".jpg"
        guard let data = image.jpegData(compressionQuality: quality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
        return name
    }

    static func load(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: directory.appendingPathComponent(name).path)
    }

    static func delete(_ name: String?) {
        guard let name else { return }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }
}

extension UIImage {
    /// 把 EXIF 方向烘焙进像素，保证发给模型的图和本地裁剪用的坐标系一致；同时限制最长边
    func normalized(maxDimension: CGFloat = 2048) -> UIImage {
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// 发给模型用的 JPEG：最长边 1600 足够看清手写，体积也小
    func jpegForModel(maxDimension: CGFloat = 1600) -> Data? {
        normalized(maxDimension: maxDimension).jpegData(compressionQuality: 0.75)
    }

    /// 按 0~1000 归一化的 [x, y, w, h] 裁剪，四周留一点余量（模型框通常略紧）
    func crop(normalizedBox box: [Double]?, padding: Double = 15) -> UIImage? {
        guard let box, box.count == 4, let cg = cgImage else { return nil }
        let w = Double(cg.width), h = Double(cg.height)
        let x0 = max(0, box[0] - padding) / 1000 * w
        let y0 = max(0, box[1] - padding) / 1000 * h
        let x1 = min(1000, box[0] + box[2] + padding) / 1000 * w
        let y1 = min(1000, box[1] + box[3] + padding) / 1000 * h
        let rect = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).integral
        guard rect.width > 20, rect.height > 20, let cropped = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped)
    }
}
