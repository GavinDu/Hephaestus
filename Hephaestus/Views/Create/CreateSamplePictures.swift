#if DEBUG
import UIKit

/// Two simple drawings for the `--ui-test-create-sample-pictures` launch
/// argument, so a UI test can start with pictures already picked.
enum CreateSamplePictures {
    static func make() -> [CreatePicture] {
        [drawing { cat($0) }, drawing { bowl($0) }].compactMap { $0 }
    }

    private static func drawing(_ draw: (CGContext) -> Void) -> CreatePicture? {
        let size = CGSize(width: 480, height: 480)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            draw(renderer.cgContext)
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { return nil }
        return CreatePicture(data: jpeg, preview: image)
    }

    private static func cat(_ context: CGContext) {
        context.setFillColor(UIColor(red: 0.93, green: 0.52, blue: 0.20, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: 110, y: 130, width: 260, height: 240))
        for ear in [[CGPoint(x: 130, y: 200), CGPoint(x: 140, y: 80), CGPoint(x: 230, y: 150)],
                    [CGPoint(x: 350, y: 200), CGPoint(x: 340, y: 80), CGPoint(x: 250, y: 150)]] {
            context.addLines(between: ear)
            context.closePath()
            context.fillPath()
        }
        context.setFillColor(UIColor.black.cgColor)
        context.fillEllipse(in: CGRect(x: 180, y: 210, width: 30, height: 36))
        context.fillEllipse(in: CGRect(x: 270, y: 210, width: 30, height: 36))
    }

    private static func bowl(_ context: CGContext) {
        context.setFillColor(UIColor(red: 0.20, green: 0.45, blue: 0.86, alpha: 1).cgColor)
        context.addArc(center: CGPoint(x: 240, y: 220), radius: 150,
                       startAngle: 0, endAngle: .pi, clockwise: false)
        context.closePath()
        context.fillPath()
        context.setFillColor(UIColor(red: 0.95, green: 0.62, blue: 0.40, alpha: 1).cgColor)
        context.fillEllipse(in: CGRect(x: 170, y: 170, width: 140, height: 60))
    }
}
#endif
