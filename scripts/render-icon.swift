import AppKit

let canvasSize = 1024
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: canvasSize,
    pixelsHigh: canvasSize,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
bitmap.size = NSSize(width: canvasSize, height: canvasSize)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvasSize, height: canvasSize).fill()

let context = NSGraphicsContext.current!.cgContext
context.translateBy(x: 0, y: 1024)
context.scaleBy(x: 1, y: -1)

func gradient(_ colors: [NSColor], at locations: [CGFloat]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors.map(\.cgColor) as CFArray,
        locations: locations
    )!
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(
    roundedRect: tile,
    cornerWidth: 185,
    cornerHeight: 185,
    transform: nil
)

context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: 24),
    blur: 34,
    color: NSColor.black.withAlphaComponent(0.32).cgColor
)
context.addPath(tilePath)
context.setFillColor(NSColor(calibratedRed: 0.04, green: 0.10, blue: 0.17, alpha: 1).cgColor)
context.fillPath()
context.restoreGState()

context.saveGState()
context.addPath(tilePath)
context.clip()
context.drawLinearGradient(
    gradient(
        [
            NSColor(calibratedRed: 0.10, green: 0.19, blue: 0.29, alpha: 1),
            NSColor(calibratedRed: 0.045, green: 0.11, blue: 0.19, alpha: 1),
            NSColor(calibratedRed: 0.025, green: 0.065, blue: 0.12, alpha: 1)
        ],
        at: [0, 0.52, 1]
    ),
    start: CGPoint(x: 210, y: 120),
    end: CGPoint(x: 780, y: 850),
    options: []
)
context.setStrokeColor(NSColor.white.withAlphaComponent(0.15).cgColor)
context.setLineWidth(4)
context.addPath(tilePath)
context.strokePath()

for index in 0..<520 {
    let x = 135.0 + CGFloat((index * 67) % 750)
    let y = 145.0 + CGFloat((index * 131) % 710)
    let color = index % 3 == 0
        ? NSColor.white.withAlphaComponent(0.012)
        : NSColor.black.withAlphaComponent(0.014)
    context.setFillColor(color.cgColor)
    context.fill(CGRect(
        x: x,
        y: y,
        width: index % 4 == 0 ? 2 : 1,
        height: index % 5 == 0 ? 2 : 1
    ))
}

let glow = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [NSColor.cyan.withAlphaComponent(0.12).cgColor, NSColor.clear.cgColor] as CFArray,
    locations: [0, 1]
)!
context.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 680, y: 540),
    startRadius: 0,
    endCenter: CGPoint(x: 680, y: 540),
    endRadius: 300,
    options: []
)
context.restoreGState()

context.saveGState()
let pageShadow = CGPath(
    roundedRect: CGRect(x: 220, y: 296, width: 584, height: 485),
    cornerWidth: 42,
    cornerHeight: 42,
    transform: nil
)
context.setShadow(
    offset: CGSize(width: 0, height: 22),
    blur: 30,
    color: NSColor.black.withAlphaComponent(0.44).cgColor
)
context.addPath(pageShadow)
context.setFillColor(NSColor(calibratedWhite: 0.1, alpha: 1).cgColor)
context.fillPath()
context.restoreGState()

func pagePath(rightPage: Bool) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 310))
    if !rightPage {
        path.addCurve(
            to: CGPoint(x: 222, y: 337),
            control1: CGPoint(x: 450, y: 274),
            control2: CGPoint(x: 282, y: 312)
        )
        path.addCurve(
            to: CGPoint(x: 239, y: 741),
            control1: CGPoint(x: 207, y: 375),
            control2: CGPoint(x: 222, y: 668)
        )
        path.addCurve(
            to: CGPoint(x: 512, y: 706),
            control1: CGPoint(x: 320, y: 728),
            control2: CGPoint(x: 438, y: 713)
        )
    } else {
        path.addCurve(
            to: CGPoint(x: 802, y: 337),
            control1: CGPoint(x: 574, y: 274),
            control2: CGPoint(x: 742, y: 312)
        )
        path.addCurve(
            to: CGPoint(x: 785, y: 741),
            control1: CGPoint(x: 817, y: 375),
            control2: CGPoint(x: 802, y: 668)
        )
        path.addCurve(
            to: CGPoint(x: 512, y: 706),
            control1: CGPoint(x: 704, y: 728),
            control2: CGPoint(x: 586, y: 713)
        )
    }
    path.closeSubpath()
    return path
}

context.saveGState()
context.addPath(pagePath(rightPage: false))
context.clip()
context.drawLinearGradient(
    gradient(
        [
            NSColor(calibratedRed: 0.99, green: 0.96, blue: 0.87, alpha: 1),
            NSColor(calibratedRed: 0.91, green: 0.87, blue: 0.77, alpha: 1)
        ],
        at: [0, 1]
    ),
    start: CGPoint(x: 240, y: 310),
    end: CGPoint(x: 520, y: 740),
    options: []
)
context.restoreGState()

context.saveGState()
context.addPath(pagePath(rightPage: true))
context.clip()
context.drawLinearGradient(
    gradient(
        [
            NSColor(calibratedRed: 1, green: 0.98, blue: 0.90, alpha: 1),
            NSColor(calibratedRed: 0.93, green: 0.91, blue: 0.83, alpha: 1)
        ],
        at: [0, 1]
    ),
    start: CGPoint(x: 520, y: 310),
    end: CGPoint(x: 820, y: 740),
    options: []
)
context.restoreGState()

context.setStrokeColor(NSColor.white.withAlphaComponent(0.75).cgColor)
context.setLineWidth(3)
context.addPath(pagePath(rightPage: false))
context.strokePath()
context.addPath(pagePath(rightPage: true))
context.strokePath()

context.saveGState()
let foldShadow = NSShadow()
foldShadow.shadowBlurRadius = 16
foldShadow.shadowOffset = .zero
foldShadow.shadowColor = NSColor.black.withAlphaComponent(0.12)
foldShadow.set()
context.setStrokeColor(NSColor(calibratedRed: 0.72, green: 0.65, blue: 0.51, alpha: 0.42).cgColor)
context.setLineWidth(3)
context.move(to: CGPoint(x: 512, y: 310))
context.addLine(to: CGPoint(x: 512, y: 707))
context.strokePath()
context.restoreGState()

context.setLineCap(.round)
context.setStrokeColor(NSColor(calibratedRed: 0.20, green: 0.27, blue: 0.31, alpha: 0.30).cgColor)
for (start, end) in [
    (CGPoint(x: 282, y: 365), CGPoint(x: 427, y: 379)),
    (CGPoint(x: 276, y: 406), CGPoint(x: 455, y: 417)),
    (CGPoint(x: 276, y: 500), CGPoint(x: 443, y: 498)),
    (CGPoint(x: 281, y: 544), CGPoint(x: 410, y: 537)),
    (CGPoint(x: 287, y: 588), CGPoint(x: 436, y: 578))
] {
    context.setLineWidth(10)
    context.move(to: start)
    context.addLine(to: end)
    context.strokePath()
}

let selection = CGMutablePath()
selection.move(to: CGPoint(x: 267, y: 438))
selection.addCurve(
    to: CGPoint(x: 476, y: 439),
    control1: CGPoint(x: 340, y: 421),
    control2: CGPoint(x: 422, y: 448)
)
selection.addLine(to: CGPoint(x: 475, y: 473))
selection.addCurve(
    to: CGPoint(x: 267, y: 474),
    control1: CGPoint(x: 410, y: 484),
    control2: CGPoint(x: 331, y: 462)
)
selection.closeSubpath()
context.addPath(selection)
context.setFillColor(NSColor(calibratedRed: 0.18, green: 0.55, blue: 1, alpha: 0.33).cgColor)
context.fillPath()
context.setStrokeColor(NSColor(calibratedRed: 0.20, green: 0.31, blue: 0.37, alpha: 0.36).cgColor)
context.setLineWidth(9)
context.move(to: CGPoint(x: 275, y: 458))
context.addLine(to: CGPoint(x: 451, y: 453))
context.strokePath()

context.setStrokeColor(NSColor(calibratedRed: 0.28, green: 0.31, blue: 0.33, alpha: 0.48).cgColor)
context.setLineWidth(10)
context.move(to: CGPoint(x: 578, y: 403))
context.addLine(to: CGPoint(x: 718, y: 412))
context.strokePath()
context.move(to: CGPoint(x: 585, y: 451))
context.addLine(to: CGPoint(x: 690, y: 455))
context.strokePath()

let translationBlue = NSColor(calibratedRed: 0.10, green: 0.55, blue: 0.98, alpha: 1)
context.saveGState()
let blueGlow = NSShadow()
blueGlow.shadowBlurRadius = 16
blueGlow.shadowOffset = .zero
blueGlow.shadowColor = translationBlue.withAlphaComponent(0.30)
blueGlow.set()
context.setStrokeColor(translationBlue.cgColor)
context.setLineWidth(14)
context.move(to: CGPoint(x: 584, y: 557))
context.addLine(to: CGPoint(x: 706, y: 559))
context.strokePath()
context.move(to: CGPoint(x: 584, y: 608))
context.addLine(to: CGPoint(x: 718, y: 604))
context.strokePath()
context.restoreGState()

context.setStrokeColor(NSColor.white.withAlphaComponent(0.98).cgColor)
context.setLineWidth(14)
context.setLineCap(.round)
context.setLineJoin(.round)
context.move(to: CGPoint(x: 689, y: 511))
context.addLine(to: CGPoint(x: 732, y: 555))
context.addLine(to: CGPoint(x: 689, y: 599))
context.strokePath()

context.setFillColor(translationBlue.withAlphaComponent(0.96).cgColor)
context.fillEllipse(in: CGRect(x: 493, y: 552, width: 17, height: 17))

NSGraphicsContext.restoreGraphicsState()

guard let data = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not encode the icon")
}
try data.write(to: URL(fileURLWithPath: "Sources/MorrowReader/Resources/MorrowReaderIcon.png"))
