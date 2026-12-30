import AppKit

/// 選單列的鵝頭，形狀和 app 圖示相同。下載時外面多一圈進度
///
/// 鵝的圖形不在 MIT 授權範圍內，請見 README 的授權說明
enum MenuBarIcon {
    static func image(fraction: Double?) -> NSImage {
        let size = fraction == nil ? NSSize(width: 19, height: 18) : NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            if let fraction {
                drawRing(fraction, in: context, size: size)
                // 脖子順著圓圈內緣切齊
                context.addEllipse(in: CGRect(x: 2.9, y: 2.9, width: size.width - 5.8, height: size.height - 5.8))
                context.clip()
                drawGoose(in: context, head: CGPoint(x: 7.8, y: 8.6), scale: 0.112, neckEnd: 210)
            } else {
                drawGoose(in: context, head: CGPoint(x: 5.6, y: 5.6), scale: 0.17, neckEnd: 138)
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawRing(_ fraction: Double, in context: CGContext, size: NSSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2), radius: CGFloat = 8.9
        context.setLineCap(.round)
        context.setLineWidth(1.7)
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.3))
        context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        guard fraction > 0 else { return }
        context.setStrokeColor(CGColor(gray: 0, alpha: 1))
        // 座標上下顛倒，所以 clockwise 要填 false 才會順時針跑
        context.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * min(fraction, 1), clockwise: false)
        context.strokePath()
    }

    /// 座標取自設計稿的鵝，原圖面向左，這裡左右翻轉。neckEnd 是脖子畫到哪裡
    private static func drawGoose(in context: CGContext, head: CGPoint, scale: CGFloat, neckEnd: CGFloat) {
        context.saveGState()
        context.translateBy(x: head.x, y: head.y)
        context.scaleBy(x: -scale, y: scale)
        context.translateBy(x: -112, y: -62)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setFillColor(CGColor(gray: 0, alpha: 1))

        let beak = CGMutablePath()
        beak.move(to: CGPoint(x: 88, y: 48))
        beak.addArc(tangent1End: CGPoint(x: 88, y: 28), tangent2End: CGPoint(x: 36, y: 65), radius: 9)
        beak.addArc(tangent1End: CGPoint(x: 28, y: 65), tangent2End: CGPoint(x: 88, y: 102), radius: 9)
        beak.addArc(tangent1End: CGPoint(x: 88, y: 102), tangent2End: CGPoint(x: 88, y: 48), radius: 9)
        beak.closeSubpath()
        context.addPath(beak)
        context.fillPath()

        let neck = CGMutablePath()
        neck.move(to: CGPoint(x: 112, y: 36))
        neck.addCurve(to: CGPoint(x: 139, y: 78), control1: CGPoint(x: 138, y: 36), control2: CGPoint(x: 144, y: 56))
        neck.addCurve(to: CGPoint(x: 136, y: 210), control1: CGPoint(x: 133, y: 112), control2: CGPoint(x: 131, y: 140))
        neck.addLine(to: CGPoint(x: 94, y: 210))
        neck.addCurve(to: CGPoint(x: 100, y: 90), control1: CGPoint(x: 106, y: 164), control2: CGPoint(x: 110, y: 120))
        neck.addCurve(to: CGPoint(x: 112, y: 36), control1: CGPoint(x: 82, y: 74), control2: CGPoint(x: 82, y: 36))
        neck.closeSubpath()
        context.clip(to: CGRect(x: 0, y: 0, width: 260, height: neckEnd))
        // 頭和嘴之間留一條縫，縮小後才分得開
        context.setBlendMode(.clear)
        context.addPath(neck)
        context.setLineWidth(1.5 / scale)
        context.strokePath()
        context.setBlendMode(.normal)
        context.addPath(neck)
        context.fillPath()
        context.setBlendMode(.clear)
        context.fillEllipse(in: CGRect(x: 107 - 9, y: 60 - 9, width: 18, height: 18))
        context.endTransparencyLayer()
        context.restoreGState()
    }
}
