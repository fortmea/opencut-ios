import CoreGraphics
import CoreText
import Foundation

/// Draws text items with Core Text (thread-safe), sized relative to the canvas height.
enum TextRasterizer {
    struct FontChoice: Hashable, Sendable {
        let postScript: String
        let name: String
    }

    /// Fonts offered to the user: PostScript name and the name shown.
    static let fonts: [FontChoice] = [
        FontChoice(postScript: "HelveticaNeue-Bold", name: "Helvetica"),
        FontChoice(postScript: "HelveticaNeue-CondensedBlack", name: "Condensada"),
        FontChoice(postScript: "AvenirNext-Heavy", name: "Avenir"),
        FontChoice(postScript: "Futura-Bold", name: "Futura"),
        FontChoice(postScript: "GillSans-UltraBold", name: "Gill Sans"),
        FontChoice(postScript: "Optima-ExtraBlack", name: "Optima"),
        FontChoice(postScript: "Georgia-Bold", name: "Georgia"),
        FontChoice(postScript: "Didot-Bold", name: "Didot"),
        FontChoice(postScript: "Baskerville-BoldItalic", name: "Baskerville"),
        FontChoice(postScript: "AmericanTypewriter-Bold", name: "Máquina"),
        FontChoice(postScript: "Menlo-Bold", name: "Menlo"),
        FontChoice(postScript: "Copperplate-Bold", name: "Copperplate"),
        FontChoice(postScript: "MarkerFelt-Wide", name: "Marcador"),
        FontChoice(postScript: "Noteworthy-Bold", name: "Caderno"),
        FontChoice(postScript: "Chalkduster", name: "Giz"),
        FontChoice(postScript: "SnellRoundhand-Black", name: "Cursiva"),
        FontChoice(postScript: "BradleyHandITCTT-Bold", name: "Manuscrita"),
        FontChoice(postScript: "Papyrus", name: "Papiro"),
    ]

    private struct Layout {
        let font: CTFont
        let lines: [String]
        let widths: [CGFloat]
        let fontSize: CGFloat
        let ascent: CGFloat
        let lineHeight: CGFloat
        let padding: CGFloat
        let size: CGSize
    }

    /// Pixel size of the rendered text (for the selection frame in the editor).
    static func size(of item: TextItem, canvasHeight: CGFloat) -> CGSize {
        layout(item, canvasHeight: canvasHeight).size
    }

    static func image(for item: TextItem, canvasHeight: CGFloat, revealedCharacters: Int, highlightedCharacters: Int = 0) -> CGImage? {
        let layout = layout(item, canvasHeight: canvasHeight)
        let width = Int(ceil(layout.size.width))
        let height = Int(ceil(layout.size.height))
        guard width > 0, height > 0, width < 16384, height < 16384,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let style = item.style
        let fontSize = layout.fontSize
        context.setAllowsAntialiasing(true)
        context.setShouldSmoothFonts(true)

        if let background = style.backgroundColor {
            let path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)),
                              cornerWidth: fontSize * 0.25, cornerHeight: fontSize * 0.25, transform: nil)
            context.addPath(path)
            context.setFillColor(background.cgColor)
            context.fillPath()
        }

        var remaining = revealedCharacters
        var highlightLeft = highlightedCharacters
        for (index, line) in layout.lines.enumerated() {
            guard remaining > 0 else { break }
            let visible = String(line.prefix(remaining))
            remaining -= line.count + 1
            let highlight = min(max(0, highlightLeft), visible.count)
            highlightLeft -= line.count + 1
            if visible.isEmpty { continue }
            let x: CGFloat
            let free = layout.size.width - 2 * layout.padding - layout.widths[index]
            switch style.alignment {
            case .left: x = layout.padding
            case .center: x = layout.padding + free / 2
            case .right: x = layout.padding + free
            }
            let baseline = layout.size.height - layout.padding - layout.ascent - CGFloat(index) * layout.lineHeight

            context.saveGState()
            if let glow = style.glowColor {
                context.setShadow(offset: .zero, blur: fontSize * 0.45, color: glow.cgColor)
            } else if style.shadow {
                context.setShadow(offset: CGSize(width: fontSize * 0.05, height: -fontSize * 0.05), blur: fontSize * 0.15,
                                  color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.65))
            }
            if let stroke = style.strokeColor, style.strokeWidth > 0 {
                let strokeLine = makeLine(visible, font: layout.font, style: style, stroke: stroke)
                context.textPosition = CGPoint(x: x, y: baseline)
                CTLineDraw(strokeLine, context)
                context.setShadow(offset: .zero, blur: 0, color: nil)
            }
            let fillLine = makeLine(visible, font: layout.font, style: style, stroke: nil,
                                    highlight: highlight > 0 ? (highlight, item.karaoke ?? .yellow) : nil)
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(fillLine, context)
            context.restoreGState()
        }
        return context.makeImage()
    }

    private static func layout(_ item: TextItem, canvasHeight: CGFloat) -> Layout {
        let style = item.style
        let fontSize = max(4, CGFloat(style.size) * canvasHeight)
        let font = CTFontCreateWithName(style.fontName as CFString, fontSize, nil)
        let lines = item.text.isEmpty ? [" "] : item.text.components(separatedBy: "\n")
        let widths = lines.map { line -> CGFloat in
            let ctLine = makeLine(line.isEmpty ? " " : line, font: font, style: style, stroke: nil)
            return CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        }
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let leading = CTFontGetLeading(font)
        let lineHeight = (ascent + descent + leading) * 1.05
        let stroke = style.strokeColor == nil ? 0 : fontSize * CGFloat(style.strokeWidth)
        var padding = fontSize * 0.12 + stroke
        if style.backgroundColor != nil { padding += fontSize * 0.25 }
        if style.glowColor != nil || style.shadow { padding += fontSize * 0.45 }
        let width = (widths.max() ?? 0) + 2 * padding
        let height = CGFloat(lines.count) * lineHeight - leading + 2 * padding
        return Layout(font: font, lines: lines, widths: widths, fontSize: fontSize, ascent: ascent,
                      lineHeight: lineHeight, padding: padding, size: CGSize(width: width, height: height))
    }

    private static func makeLine(_ text: String, font: CTFont, style: TextStyle, stroke: RGBA?, highlight: (count: Int, color: RGBA)? = nil) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): style.color.cgColor,
            NSAttributedString.Key(kCTKernAttributeName as String): CGFloat(style.letterSpacing) * CTFontGetSize(font),
        ]
        if let stroke {
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = stroke.cgColor
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = style.strokeWidth * 200
        }
        let string = NSMutableAttributedString(string: text, attributes: attributes)
        if let highlight, highlight.count > 0 {
            let length = String(text.prefix(highlight.count)).utf16.count
            string.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: highlight.color.cgColor,
                                range: NSRange(location: 0, length: length))
        }
        return CTLineCreateWithAttributedString(string as CFAttributedString)
    }
}
