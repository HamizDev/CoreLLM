import UIKit
import Metal
import CoreImage
import CoreImage.CIFilterBuiltins

/// GPU 图像处理与渲染加速工具（Metal + CoreImage）。
/// 用于聊天附件/大图缩放、缩略图生成与查看器图片预处理，优先在 Metal GPU 上执行 Lanczos 缩放。
enum GPURender {
    static let metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()

    static let ciContext: CIContext = {
        if let device = metalDevice {
            return CIContext(mtlDevice: device, options: [.cacheIntermediates: false])
        }
        return CIContext(options: [.useSoftwareRenderer: false])
    }()

    static var backendName: String {
        if let device = metalDevice {
            return "Metal GPU (\(device.name))"
        }
        return "CoreImage CPU"
    }

    /// 使用 Metal/CoreImage 将图片按最长边限制缩放并压缩为 JPEG；失败时回退系统缩略图 API。
    static func downscaleJPEG(_ image: UIImage, maxDimension: CGFloat, quality: CGFloat = 0.82) -> Data? {
        guard let cg = image.cgImage else {
            return image.preparingThumbnail(of: CGSize(width: maxDimension, height: maxDimension))?
                .jpegData(compressionQuality: quality) ?? image.jpegData(compressionQuality: quality)
        }
        let input = CIImage(cgImage: cg)
        let width = input.extent.width
        let height = input.extent.height
        guard width > 1, height > 1 else { return image.jpegData(compressionQuality: quality) }
        let longest = max(width, height)
        let scale = min(1.0, maxDimension / longest)
        let output: CIImage
        if scale < 0.999 {
            let filter = CIFilter(name: "CILanczosScaleTransform")
            filter?.setValue(input, forKey: kCIInputImageKey)
            filter?.setValue(scale, forKey: kCIInputScaleKey)
            filter?.setValue(1.0, forKey: kCIInputAspectRatioKey)
            output = filter?.outputImage ?? input
        } else {
            output = input
        }
        guard let rendered = ciContext.createCGImage(output, from: output.extent) else {
            return image.preparingThumbnail(of: CGSize(width: maxDimension, height: maxDimension))?
                .jpegData(compressionQuality: quality) ?? image.jpegData(compressionQuality: quality)
        }
        return UIImage(cgImage: rendered).jpegData(compressionQuality: quality)
    }
}
