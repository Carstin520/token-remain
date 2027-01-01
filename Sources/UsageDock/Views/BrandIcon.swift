import AppKit
import SwiftUI

/// Renders each provider's authentic brand mark from one centralized mapping.
///
/// Claude and Codex retain their existing artwork. Every other provider uses a
/// bundled vendor artwork: full-color marks keep their original colors, while
/// single-color marks use the provider accent supplied by the surrounding UI.
struct BrandIcon: View {
    struct Artwork: Equatable {
        let resourceName: String
        let isTemplate: Bool
        /// Extra inner padding applied only when rasterizing the menu-bar
        /// attachment. Zero keeps the vendor canvas. Grok's Lobe mark is a
        /// diagonal that touches the PNG edges, so it needs room or the 13pt
        /// status-item glyph sits off the percent baseline.
        var menuBarPaddingRatio: CGFloat = 0
        /// Hand-made template for monochrome menu bars, for full-color tiles
        /// whose silhouette cannot be derived from the colored artwork.
        var monochromeResourceName: String?
    }

    let provider: ProviderQuota.Provider
    var color: Color?

    private var tint: Color {
        color ?? DashboardTheme.accent(for: provider)
    }

    @ViewBuilder
    var body: some View {
        switch provider {
        case .claude:
            Image(nsImage: Self.claudeImage())
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(tint)
                .accessibilityLabel(provider.rawValue)
        case .thirdParty:
            Image(nsImage: GenericRobotGlyph.image(size: 64))
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(tint)
                .accessibilityLabel(provider.displayName)
        case .codex:
            Canvas { context, size in
                let rect = CGRect(origin: .zero, size: size)
                context.fill(
                    CodexBrandGlyph.flower(in: rect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(hex: 0xC49AF8),
                            Color(hex: 0x6A78FF),
                            Color(hex: 0x245BFF)
                        ]),
                        startPoint: CGPoint(x: rect.midX, y: rect.minY),
                        endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                    )
                )
                context.stroke(
                    CodexBrandGlyph.prompt(in: rect),
                    with: .color(.white),
                    style: StrokeStyle(
                        lineWidth: min(size.width, size.height) * CodexBrandGlyph.promptStrokeRatio,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
            .accessibilityLabel(provider.rawValue)
        default:
            if let artwork = Self.artwork(for: provider) {
                Image(nsImage: Self.providerImage(artwork, provider: provider))
                    .resizable()
                    .renderingMode(artwork.isTemplate ? .template : .original)
                    .scaledToFit()
                    .foregroundStyle(tint)
                    .accessibilityLabel(provider.rawValue)
            } else {
                Image(systemName: Self.fallbackSymbolName(for: provider))
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(tint)
                    .accessibilityLabel(provider.rawValue)
            }
        }
    }

    /// Returns provider artwork for menu-bar attachments. Template SVGs follow
    /// the current appearance; full-color assets retain their vendor palette.
    static func image(
        for provider: ProviderQuota.Provider,
        size: CGFloat = 32
    ) -> NSImage {
        let image: NSImage
        switch provider {
        case .claude:
            image = claudeImage().copy() as? NSImage
                ?? NSImage(size: NSSize(width: size, height: size))
            image.isTemplate = true
        case .thirdParty:
            image = GenericRobotGlyph.image(size: size)
        case .codex:
            image = CodexBrandGlyph.colorImage(size: size)
            image.isTemplate = false
        default:
            guard let artwork = artwork(for: provider) else {
                return fallbackImage(for: provider, size: size)
            }
            image = providerImage(artwork, provider: provider).copy() as? NSImage
                ?? fallbackImage(for: provider, size: size)
            image.isTemplate = artwork.isTemplate
        }

        image.size = NSSize(width: size, height: size)
        return image
    }

    /// Official color of single-color marks whose bundled artwork is a
    /// template. Marks whose brand is black/white stay appearance-adaptive.
    static func menuBarBrandTint(for provider: ProviderQuota.Provider) -> NSColor? {
        switch provider {
        case .claude:
            return NSColor(srgbRed: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255, alpha: 1)
        default:
            return nil
        }
    }

    /// Rasterizes a status-item glyph whose point size matches the attachment
    /// bounds and leaves breathing room around edge-flush marks such as Grok.
    /// Monochrome glyphs are templates colored later by the status item's
    /// attachment cell; `colored` keeps each brand's own palette instead.
    static func menuBarImage(
        for provider: ProviderQuota.Provider,
        size: CGFloat,
        colored: Bool = false
    ) -> NSImage {
        var source = image(for: provider, size: size)
        if !colored, !source.isTemplate {
            if provider == .codex {
                source = CodexBrandGlyph.monochromeImage(size: size)
            } else if let name = artwork(for: provider)?.monochromeResourceName,
                      let url = resourceURL(for: Artwork(resourceName: name, isTemplate: true)),
                      let template = NSImage(contentsOf: url) {
                template.isTemplate = true
                source = template
            } else {
                source = monochromeMask(image(for: provider, size: 64)) ?? source
            }
        }
        // Windsurf's artwork is entirely white, even in its color asset.
        // Keep this monochrome brand adaptive in either menu-bar mode.
        if colored, provider == .windsurf {
            source = monochromeMask(source) ?? source
        }
        let paddingRatio = artwork(for: provider)?.menuBarPaddingRatio ?? 0
        let rendered = rasterizeForMenuBar(source, pointSize: size, paddingRatio: paddingRatio)
        if colored, provider == .kimi {
            return appearanceAdaptiveWhiteInk(rendered)
        }
        guard colored, let tint = menuBarBrandTint(for: provider) else { return rendered }
        let tinted = NSImage(size: rendered.size, flipped: false) { rect in
            rendered.draw(in: rect)
            tint.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        return tinted
    }

    /// Kimi combines a white letter with a blue accent. Adapt only the white
    /// strokes at draw time so the letter survives appearance changes while
    /// the accent keeps its brand color. Never cache an appearance's pixels.
    private static func appearanceAdaptiveWhiteInk(_ source: NSImage) -> NSImage {
        var proposed = NSRect(origin: .zero, size: source.size)
        guard let original = source.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
              let context = CGContext(
                data: nil, width: original.width, height: original.height,
                bitsPerComponent: 8, bytesPerRow: original.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return source }
        context.draw(original, in: CGRect(x: 0, y: 0, width: original.width, height: original.height))
        for pixel in 0..<(original.width * original.height) {
            let offset = pixel * 4
            let alpha = Double(data[offset + 3])
            let channels = (0..<3).map { Double(data[offset + $0]) }
            if alpha == 0 || channels.min()! <= alpha * 0.92 || channels.max()! - channels.min()! >= alpha * 0.08 {
                data[offset + 3] = 0
            }
            data[offset] = 0; data[offset + 1] = 0; data[offset + 2] = 0
        }
        guard let whiteMask = context.makeImage() else { return source }
        let result = NSImage(size: source.size, flipped: false) { rect in
            source.draw(in: rect)
            guard let drawing = NSGraphicsContext.current?.cgContext else { return false }
            drawing.saveGState()
            drawing.clip(to: rect, mask: whiteMask)
            NSColor.labelColor.setFill()
            rect.fill()
            drawing.restoreGState()
            return true
        }
        result.cacheMode = .never
        result.isTemplate = false
        return result
    }

    /// Turns full-color artwork into a template alpha mask. White details
    /// enclosed by colored ink (Kiro's ghost on its tile) become transparent
    /// cutouts so the mark stays readable instead of collapsing into a solid
    /// block; free-standing white strokes (Kimi's K, Windsurf) stay ink.
    static func monochromeMask(_ source: NSImage) -> NSImage? {
        let pixels = 128
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        var proposed = NSRect(origin: .zero, size: source.size)
        guard let original = source.cgImage(forProposedRect: &proposed, context: nil, hints: nil),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                      bytesPerRow: pixels * 4, space: colorSpace, bitmapInfo: format),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.interpolationQuality = .high
        context.draw(original, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        let rowBytes = context.bytesPerRow
        var white = [Bool](repeating: false, count: pixels * pixels)
        var ink = [Bool](repeating: false, count: pixels * pixels)
        for y in 0..<pixels {
            for x in 0..<pixels {
                let offset = y * rowBytes + x * 4
                let alpha = Double(data[offset + 3])
                guard alpha > 0 else { continue }
                let channels = (0..<3).map { Double(data[offset + $0]) }
                let isWhite = channels.min()! > alpha * 0.92 && channels.max()! - channels.min()! < alpha * 0.08
                white[y * pixels + x] = isWhite
                ink[y * pixels + x] = !isWhite && alpha > 128
            }
        }
        // Colored ink on all four sides marks a white pixel as a tile detail.
        func enclosed(_ x: Int, _ y: Int) -> Bool {
            (0..<x).contains { ink[y * pixels + $0] }
                && (x + 1..<pixels).contains { ink[y * pixels + $0] }
                && (0..<y).contains { ink[$0 * pixels + x] }
                && (y + 1..<pixels).contains { ink[$0 * pixels + x] }
        }
        for y in 0..<pixels {
            for x in 0..<pixels {
                let offset = y * rowBytes + x * 4
                guard data[offset + 3] > 0 else { continue }
                if white[y * pixels + x], enclosed(x, y) { data[offset + 3] = 0 }
                // Premultiplied black: the template only uses alpha.
                data[offset] = 0; data[offset + 1] = 0; data[offset + 2] = 0
            }
        }
        guard let mask = context.makeImage() else { return nil }
        let image = NSImage(cgImage: mask, size: source.size)
        image.isTemplate = true
        return image
    }

    static func artwork(for provider: ProviderQuota.Provider) -> Artwork? {
        switch provider {
        case .claude, .codex:
            return nil
        case .cursor:
            return Artwork(resourceName: "cursor", isTemplate: true)
        case .grokBot:
            return Artwork(
                resourceName: "grok-bot",
                isTemplate: false,
                monochromeResourceName: "grok-bot-mono"
            )
        case .grok:
            return Artwork(
                resourceName: "grok",
                isTemplate: true,
                menuBarPaddingRatio: 0.14
            )
        case .zai, .zaiTeam:
            return Artwork(resourceName: "zai", isTemplate: true)
        case .copilot:
            return Artwork(resourceName: "github-copilot", isTemplate: true)
        case .devin:
            return Artwork(resourceName: "devin", isTemplate: false)
        case .windsurf:
            return Artwork(resourceName: "windsurf", isTemplate: false)
        case .openrouter:
            return Artwork(resourceName: "openrouter", isTemplate: false)
        case .antigravity:
            return Artwork(resourceName: "antigravity", isTemplate: false)
        case .opencode:
            return Artwork(resourceName: "opencode", isTemplate: true)
        case .deepseek:
            return Artwork(resourceName: "deepseek", isTemplate: false)
        case .kimi:
            return Artwork(resourceName: "kimi", isTemplate: false)
        case .minimax:
            return Artwork(resourceName: "minimax", isTemplate: false)
        case .mimo:
            return Artwork(resourceName: "mimo", isTemplate: true)
        case .qoder:
            return Artwork(resourceName: "qoder", isTemplate: false)
        case .kiro:
            return Artwork(resourceName: "kiro", isTemplate: false)
        case .volcengine:
            return Artwork(resourceName: "volcengine", isTemplate: false)
        case .ollama:
            return Artwork(resourceName: "ollama", isTemplate: true)
        case .alibabaTokenPlan:
            return Artwork(resourceName: "bailian", isTemplate: false)
        case .muse, .museCode:
            return Artwork(resourceName: "muse", isTemplate: false)
        case .amp:
            return Artwork(resourceName: "amp", isTemplate: false)
        case .factory, .augment:
            // No Lobe Icons mark yet; the generic fallback glyph is used.
            return nil
        case .thirdParty:
            return nil
        }
    }

    static func resourceURL(for artwork: Artwork) -> URL? {
        if let bundled = AppResourceBundle.bundle.url(
            forResource: artwork.resourceName,
            withExtension: "png",
            subdirectory: "ProviderIcons"
        ) {
            return bundled
        }

        #if DEBUG
        // SwiftPM deliberately excludes app resources. Tests and direct debug
        // binaries therefore resolve the checked-in asset beside this source.
        let sourceResource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/ProviderIcons")
            .appendingPathComponent(artwork.resourceName)
            .appendingPathExtension("png")
        if FileManager.default.fileExists(atPath: sourceResource.path) {
            return sourceResource
        }
        #endif

        return nil
    }

    /// Decoded bundle artwork. Views draw these on every body evaluation,
    /// and reading the file each time put disk I/O on the main thread during
    /// layout. Raw artwork does not depend on appearance, and callers that
    /// change an image copy it first (`image(for:size:)`).
    private static let loadedArtwork = NSCache<NSString, NSImage>()

    /// Parsed artwork is reloaded from the bundle on the next use.
    static func releaseLoadedArtwork() {
        loadedArtwork.removeAllObjects()
    }

    private static func providerImage(
        _ artwork: Artwork,
        provider: ProviderQuota.Provider
    ) -> NSImage {
        let key = "\(provider.rawValue)|\(artwork.resourceName)" as NSString
        if let cached = loadedArtwork.object(forKey: key) { return cached }
        guard let url = resourceURL(for: artwork),
              let image = NSImage(contentsOf: url) else {
            return fallbackImage(for: provider, size: 32)
        }
        image.isTemplate = artwork.isTemplate
        image.accessibilityDescription = provider.rawValue
        loadedArtwork.setObject(image, forKey: key)
        return image
    }

    static func claudeResourceURL() -> URL? {
        if let bundled = AppResourceBundle.bundle.url(forResource: "claude", withExtension: "png") {
            return bundled
        }
        #if DEBUG
        // Match the other providers' source-asset lookup in SwiftPM tests.
        let sourceResource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/claude.png")
        if FileManager.default.fileExists(atPath: sourceResource.path) {
            return sourceResource
        }
        #endif
        return nil
    }

    private static func claudeImage() -> NSImage {
        if let cached = loadedArtwork.object(forKey: "claude") { return cached }
        if let image = claudeResourceURL().flatMap(NSImage.init(contentsOf:)) {
            loadedArtwork.setObject(image, forKey: "claude")
            return image
        }
        return NSImage(
            systemSymbolName: "questionmark.circle",
            accessibilityDescription: ProviderQuota.Provider.claude.rawValue
        )
            ?? NSImage(size: NSSize(width: 32, height: 32))
    }

    static func fallbackSymbolName(for provider: ProviderQuota.Provider) -> String {
        switch provider {
        case .factory: "f.square"
        case .augment: "a.square"
        default: "questionmark.circle"
        }
    }

    /// Draws `source` into a 2× bitmap of `pointSize`. When `paddingRatio` is
    /// positive, the mark is scaled into a centered inner square so spikes
    /// that touch the vendor canvas no longer flush against neighboring text.
    static func rasterizeForMenuBar(
        _ source: NSImage,
        pointSize: CGFloat,
        paddingRatio: CGFloat
    ) -> NSImage {
        let scale: CGFloat = 2
        let pixels = max(1, Int((pointSize * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return source
        }
        rep.size = NSSize(width: pointSize, height: pointSize)

        // The bitmap context is sized in points (`rep.size`), not pixels.
        let clampedPad = min(max(paddingRatio, 0), 0.4)
        let pad = clampedPad * pointSize
        let inner = max(1, pointSize - 2 * pad)
        let dest = NSRect(x: pad, y: pad, width: inner, height: inner)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        source.draw(
            in: dest,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: false,
            hints: [.interpolation: NSImageInterpolation.high]
        )
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: pointSize, height: pointSize))
        image.addRepresentation(rep)
        image.isTemplate = source.isTemplate
        return image
    }

    private static func fallbackImage(
        for provider: ProviderQuota.Provider,
        size: CGFloat
    ) -> NSImage {
        let image = NSImage(
            systemSymbolName: fallbackSymbolName(for: provider),
            accessibilityDescription: provider.rawValue
        ) ?? NSImage(size: NSSize(width: size, height: size))
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        return image
    }
}

enum CodexBrandGlyph {
    static let promptStrokeRatio: CGFloat = 0.115

    static func flower(in rect: CGRect) -> Path {
        func ellipse(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(
                x: rect.minX + x * rect.width,
                y: rect.minY + y * rect.height,
                width: width * rect.width,
                height: height * rect.height
            )
        }

        var path = Path()
        // A filled center joins six overlapping rounded lobes into one smooth
        // flower/cloud silhouette without raster cutout edges.
        path.addEllipse(in: ellipse(0.20, 0.20, 0.60, 0.60))
        path.addEllipse(in: ellipse(0.30, 0.04, 0.40, 0.40))
        path.addEllipse(in: ellipse(0.56, 0.16, 0.38, 0.40))
        path.addEllipse(in: ellipse(0.58, 0.45, 0.38, 0.40))
        path.addEllipse(in: ellipse(0.34, 0.58, 0.40, 0.38))
        path.addEllipse(in: ellipse(0.08, 0.44, 0.40, 0.42))
        path.addEllipse(in: ellipse(0.06, 0.16, 0.42, 0.42))
        return path
    }

    static func prompt(in rect: CGRect) -> Path {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + x * rect.width,
                y: rect.minY + y * rect.height
            )
        }

        var path = Path()
        path.move(to: point(0.30, 0.34))
        path.addLine(to: point(0.45, 0.50))
        path.addLine(to: point(0.30, 0.66))
        path.move(to: point(0.55, 0.66))
        path.addLine(to: point(0.73, 0.66))
        return path
    }

    static func monochromeImage(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(flower(in: rect).cgPath)
            context.fillPath()
            context.setBlendMode(.clear)
            context.addPath(prompt(in: rect).cgPath)
            context.setLineWidth(min(rect.width, rect.height) * promptStrokeRatio)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func colorImage(size: CGFloat) -> NSImage {
        let dimensions = NSSize(width: size, height: size)
        let image = NSImage(size: dimensions, flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }

            context.saveGState()
            context.addPath(flower(in: rect).cgPath)
            context.clip()

            let colors = [
                NSColor(srgbRed: 0xC4 / 255, green: 0x9A / 255, blue: 0xF8 / 255, alpha: 1).cgColor,
                NSColor(srgbRed: 0x6A / 255, green: 0x78 / 255, blue: 0xFF / 255, alpha: 1).cgColor,
                NSColor(srgbRed: 0x24 / 255, green: 0x5B / 255, blue: 0xFF / 255, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.55, 1]
            ) {
                context.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: rect.midX, y: rect.minY),
                    end: CGPoint(x: rect.midX, y: rect.maxY),
                    options: []
                )
            }
            context.restoreGState()

            context.addPath(prompt(in: rect).cgPath)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(min(rect.width, rect.height) * promptStrokeRatio)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Original neutral mark for user-configured services; not a vendor logo.
/// One vector drawing serves both SwiftUI cards and AppKit status attachments.
enum GenericRobotGlyph {
    static func image(size: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width, y: rect.height)
            context.setFillColor(NSColor.black.cgColor)
            context.addPath(CGPath(roundedRect: CGRect(x: 0.12, y: 0.26, width: 0.76, height: 0.60),
                                   cornerWidth: 0.15, cornerHeight: 0.15, transform: nil))
            context.fillPath()
            context.fill(CGRect(x: 0.46, y: 0.13, width: 0.08, height: 0.18))
            context.fillEllipse(in: CGRect(x: 0.41, y: 0.05, width: 0.18, height: 0.18))
            context.setBlendMode(.clear)
            for x in [0.29, 0.59] {
                context.fillEllipse(in: CGRect(x: x, y: 0.44, width: 0.12, height: 0.14))
            }
            context.fill(CGRect(x: 0.34, y: 0.68, width: 0.32, height: 0.06))
            return true
        }
        image.isTemplate = true
        return image
    }
}
