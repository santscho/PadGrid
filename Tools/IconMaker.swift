//
//  IconMaker.swift
//  Build tool
//
//  Renders the AppIcon.iconset images with AppKit. Not part of the app.
//

import AppKit

@main
struct IconMaker {

    static func main() {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2 else {
            FileHandle.standardError.write(Data("usage: iconmaker <output.iconset>\n".utf8))
            exit(2)
        }

        let outputDirectory = URL(fileURLWithPath: arguments[1], isDirectory: true)
        let specifications: [(name: String, size: Int)] = [
            ("icon_16x16", 16),
            ("icon_16x16@2x", 32),
            ("icon_32x32", 32),
            ("icon_32x32@2x", 64),
            ("icon_128x128", 128),
            ("icon_128x128@2x", 256),
            ("icon_256x256", 256),
            ("icon_256x256@2x", 512),
            ("icon_512x512", 512),
            ("icon_512x512@2x", 1024)
        ]

        do {
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

            for specification in specifications {
                guard let data = renderPNG(pixelSize: specification.size) else {
                    FileHandle.standardError.write(Data("iconmaker: cannot render \(specification.size) px\n".utf8))
                    exit(1)
                }
                try data.write(to: outputDirectory.appendingPathComponent("\(specification.name).png"))
            }
        } catch {
            FileHandle.standardError.write(Data("iconmaker: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func renderPNG(pixelSize: Int) -> Data? {
        guard let representation = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: representation)

        let side = CGFloat(pixelSize)
        let inset = side * 0.055
        let body = NSRect(x: inset, y: inset, width: side - inset * 2, height: side - inset * 2)
        let bodyPath = NSBezierPath(
            roundedRect: body,
            xRadius: body.width * 0.225,
            yRadius: body.width * 0.225
        )

        let gradient = NSGradient(colors: [
            NSColor(srgbRed: 0.42, green: 0.49, blue: 0.60, alpha: 1),
            NSColor(srgbRed: 0.13, green: 0.15, blue: 0.21, alpha: 1)
        ])
        gradient?.draw(in: bodyPath, angle: -90)

        NSColor.white.withAlphaComponent(0.18).setStroke()
        bodyPath.lineWidth = max(1, side * 0.004)
        bodyPath.stroke()

        let tile = body.width * 0.19
        let gap = body.width * 0.085
        let gridSide = tile * 3 + gap * 2
        let originX = body.midX - gridSide / 2
        let originY = body.midY - gridSide / 2

        NSColor.white.withAlphaComponent(0.93).setFill()
        for row in 0..<3 {
            for column in 0..<3 {
                let rect = NSRect(
                    x: originX + CGFloat(column) * (tile + gap),
                    y: originY + CGFloat(row) * (tile + gap),
                    width: tile,
                    height: tile
                )
                NSBezierPath(
                    roundedRect: rect,
                    xRadius: tile * 0.28,
                    yRadius: tile * 0.28
                ).fill()
            }
        }

        return representation.representation(using: .png, properties: [:])
    }
}
