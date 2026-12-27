import AppKit

// MARK: - Tools and style

enum AnnotationTool: String, CaseIterable, Identifiable {
    case rectangle, ellipse, arrow, line, pen, highlighter, spotlight, mosaic, redact, text, number

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .pen: "pencil"
        case .highlighter: "highlighter"
        case .spotlight: "flashlight.on.fill"
        case .mosaic: "squareshape.split.3x3"
        case .redact: "rectangle.fill"
        case .text: "textformat"
        case .number: "1.circle"
        }
    }

    /// Single-key shortcut used while a capture is being edited.
    var shortcutKey: String {
        switch self {
        case .rectangle: "r"
        case .ellipse: "o"
        case .arrow: "a"
        case .line: "l"
        case .pen: "p"
        case .highlighter: "h"
        case .spotlight: "s"
        case .mosaic: "m"
        case .redact: "b"
        case .text: "t"
        case .number: "n"
        }
    }

    var title: String {
        switch self {
        case .rectangle: L10n.annotationRectangle
        case .ellipse: L10n.annotationEllipse
        case .arrow: L10n.annotationArrow
        case .line: L10n.annotationLine
        case .pen: L10n.annotationPen
        case .highlighter: L10n.annotationHighlighter
        case .spotlight: L10n.annotationSpotlight
        case .mosaic: L10n.annotationMosaic
        case .redact: L10n.annotationRedact
        case .text: L10n.annotationText
        case .number: L10n.annotationNumber
        }
    }

    var usesColor: Bool { self != .mosaic && self != .spotlight && self != .redact }

    /// Whether the options row (sizes, colors, arrow styles) applies.
    var hasOptions: Bool { self != .spotlight && self != .redact }

    var isTwoPointShape: Bool {
        switch self {
        case .rectangle, .ellipse, .arrow, .line, .spotlight, .redact: true
        default: false
        }
    }

    var isFreehand: Bool {
        switch self {
        case .pen, .highlighter, .mosaic: true
        default: false
        }
    }

    /// Stroke width, font size (text) or badge diameter (number) for the
    /// three size levels shown in the options bar.
    func lineWidth(level: Int) -> CGFloat {
        let index = max(0, min(2, level))
        switch self {
        case .highlighter: return [10, 18, 28][index]
        case .mosaic: return [12, 22, 36][index]
        case .pen: return [2, 4, 7][index]
        case .text: return [16, 22, 32][index]
        case .number: return [20, 26, 34][index]
        default: return [2, 4, 6][index]
        }
    }
}

enum AnnotationPalette {
    static var colors: [NSColor] {
        [
            NSColor(srgbRed: 0.96, green: 0.26, blue: 0.21, alpha: 1),
            NSColor(srgbRed: 1.00, green: 0.60, blue: 0.00, alpha: 1),
            NSColor(srgbRed: 1.00, green: 0.84, blue: 0.00, alpha: 1),
            NSColor(srgbRed: 0.30, green: 0.75, blue: 0.31, alpha: 1),
            NSColor(srgbRed: 0.13, green: 0.59, blue: 0.95, alpha: 1),
            NSColor(srgbRed: 0.61, green: 0.32, blue: 0.85, alpha: 1),
            NSColor(srgbRed: 0.00, green: 0.00, blue: 0.00, alpha: 1),
            NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)
        ]
    }

    static func color(_ index: Int) -> NSColor {
        let all = colors
        return all[max(0, min(all.count - 1, index))]
    }
}

struct AnnotationStyle: Equatable {
    var colorIndex = 0
    var sizeLevel = 1
    /// 0 tapered (default), 1 open head, 2 filled head, 3 double-headed.
    var arrowStyle = 0

    private static let defaultsKey = "screenshot_annotation_style"

    /// The style used last time, so a new capture starts where the user left off.
    static func load() -> AnnotationStyle {
        guard let values = UserDefaults.standard.array(forKey: defaultsKey) as? [Int], values.count == 3 else {
            return AnnotationStyle()
        }
        return AnnotationStyle(colorIndex: values[0], sizeLevel: values[1], arrowStyle: values[2])
    }

    func save() {
        UserDefaults.standard.set([colorIndex, sizeLevel, arrowStyle], forKey: Self.defaultsKey)
    }
}

struct Annotation: Identifiable, Equatable {
    let id: UUID
    var tool: AnnotationTool
    var colorIndex: Int
    var sizeLevel: Int
    var arrowStyle: Int
    /// Two-point shapes: [start, end]. Freehand: every sampled point.
    /// Text: [origin]. Number: [center].
    var points: [CGPoint]
    var text: String
    var number: Int

    init(
        tool: AnnotationTool,
        style: AnnotationStyle,
        points: [CGPoint],
        text: String = "",
        number: Int = 0
    ) {
        self.id = UUID()
        self.tool = tool
        self.colorIndex = style.colorIndex
        self.sizeLevel = style.sizeLevel
        self.arrowStyle = style.arrowStyle
        self.points = points
        self.text = text
        self.number = number
    }

    var color: NSColor { AnnotationPalette.color(colorIndex) }
    var width: CGFloat { tool.lineWidth(level: sizeLevel) }
    var style: AnnotationStyle { AnnotationStyle(colorIndex: colorIndex, sizeLevel: sizeLevel, arrowStyle: arrowStyle) }

    func offset(by delta: CGSize) -> Annotation {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
        return copy
    }
}

// MARK: - Rendering

@MainActor
enum AnnotationRenderer {
    static func textAttributes(for annotation: Annotation) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: annotation.width, weight: .semibold),
            .foregroundColor: annotation.color
        ]
    }

    static func textBounds(_ annotation: Annotation) -> CGRect {
        guard let origin = annotation.points.first else { return .zero }
        let size = (annotation.text as NSString).size(withAttributes: textAttributes(for: annotation))
        return CGRect(origin: origin, size: size)
    }

    static func numberRect(_ annotation: Annotation) -> CGRect {
        guard let center = annotation.points.first else { return .zero }
        let diameter = annotation.width
        return CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
    }

    static func polylinePath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.1, y: first.y))
        } else {
            for point in points.dropFirst() { path.addLine(to: point) }
        }
        return path
    }

    /// Outline used for drawing (except arrow/text/number) and hit testing.
    static func basePath(_ annotation: Annotation) -> CGPath? {
        let points = annotation.points
        switch annotation.tool {
        case .rectangle, .ellipse, .spotlight, .redact:
            guard points.count >= 2 else { return nil }
            let rect = CGRect(
                x: min(points[0].x, points[1].x),
                y: min(points[0].y, points[1].y),
                width: abs(points[1].x - points[0].x),
                height: abs(points[1].y - points[0].y)
            )
            return annotation.tool == .ellipse ? CGPath(ellipseIn: rect, transform: nil) : CGPath(rect: rect, transform: nil)
        case .line, .arrow:
            guard points.count >= 2 else { return nil }
            let path = CGMutablePath()
            path.move(to: points[0])
            path.addLine(to: points[1])
            return path
        case .pen, .highlighter, .mosaic:
            return polylinePath(points)
        case .text, .number:
            return nil
        }
    }

    /// A tapered, filled arrow similar to the one used by Xnip.
    static func arrowPath(from start: CGPoint, to end: CGPoint, width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1 else { return path }
        let ux = dx / length, uy = dy / length
        let nx = -uy, ny = ux
        let headLength = min(length * 0.6, width * 4 + 10)
        let headHalf = width * 2 + 5
        let neckHalf = width * 0.8
        let tailHalf = max(0.6, width * 0.25)
        let base = CGPoint(x: end.x - ux * headLength, y: end.y - uy * headLength)
        func offset(_ point: CGPoint, _ amount: CGFloat) -> CGPoint {
            CGPoint(x: point.x + nx * amount, y: point.y + ny * amount)
        }
        path.move(to: offset(start, tailHalf))
        path.addLine(to: offset(base, neckHalf))
        path.addLine(to: offset(base, headHalf))
        path.addLine(to: end)
        path.addLine(to: offset(base, -headHalf))
        path.addLine(to: offset(base, -neckHalf))
        path.addLine(to: offset(start, -tailHalf))
        path.closeSubpath()
        return path
    }

    static func spotlightRect(_ annotation: Annotation) -> CGRect? {
        guard annotation.tool == .spotlight, annotation.points.count >= 2 else { return nil }
        let a = annotation.points[0], b = annotation.points[1]
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    /// Filled triangular head with its tip at `tip`, pointing away from `from`.
    /// Returns the path and the point where the shaft should end.
    private static func arrowHead(tip: CGPoint, from: CGPoint, width: CGFloat) -> (CGPath, CGPoint) {
        let dx = tip.x - from.x, dy = tip.y - from.y
        let length = max(hypot(dx, dy), 0.001)
        let ux = dx / length, uy = dy / length
        let headLength = min(length * 0.7, width * 3 + 9)
        let half = width * 1.6 + 4
        let base = CGPoint(x: tip.x - ux * headLength, y: tip.y - uy * headLength)
        let path = CGMutablePath()
        path.move(to: tip)
        path.addLine(to: CGPoint(x: base.x - uy * half, y: base.y + ux * half))
        path.addLine(to: CGPoint(x: base.x + uy * half, y: base.y - ux * half))
        path.closeSubpath()
        return (path, base)
    }

    private static func drawArrow(_ annotation: Annotation, in context: CGContext) {
        let start = annotation.points[0], end = annotation.points[1]
        let width = annotation.width
        let color = annotation.color.cgColor
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.arrowStyle {
        case 1: // Line with an open "V" head.
            let dx = end.x - start.x, dy = end.y - start.y
            let length = max(hypot(dx, dy), 0.001)
            let ux = dx / length, uy = dy / length
            let wing = min(length * 0.6, width * 3 + 10)
            let angle: CGFloat = .pi / 6.5
            let path = CGMutablePath()
            path.move(to: start)
            path.addLine(to: end)
            for sign in [-1.0, 1.0] as [CGFloat] {
                let c = cos(angle), s = sin(angle) * sign
                let wx = -(ux * c - uy * s), wy = -(uy * c + ux * s)
                path.move(to: end)
                path.addLine(to: CGPoint(x: end.x + wx * wing, y: end.y + wy * wing))
            }
            context.addPath(path)
            context.strokePath()
        case 2, 3: // Line with filled head(s).
            let (head, base) = arrowHead(tip: end, from: start, width: width)
            var shaftStart = start
            if annotation.arrowStyle == 3 {
                let (tail, tailBase) = arrowHead(tip: start, from: end, width: width)
                context.addPath(tail)
                context.fillPath()
                shaftStart = tailBase
            }
            context.move(to: shaftStart)
            context.addLine(to: base)
            context.strokePath()
            context.addPath(head)
            context.fillPath()
        default: // Tapered, filled.
            context.addPath(arrowPath(from: start, to: end, width: width))
            context.fillPath()
        }
    }

    static func draw(_ annotation: Annotation, mosaicSource: (() -> Void)?) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let color = annotation.color
        context.saveGState()
        defer { context.restoreGState() }

        switch annotation.tool {
        case .rectangle, .ellipse, .line, .pen:
            guard let path = basePath(annotation) else { return }
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(annotation.width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.strokePath()

        case .arrow:
            guard annotation.points.count >= 2 else { return }
            drawArrow(annotation, in: context)

        case .spotlight:
            // Drawn by AnnotationController as a dimmed layer over the selection.
            break

        case .highlighter:
            guard let path = basePath(annotation) else { return }
            context.setBlendMode(.multiply)
            context.addPath(path)
            context.setStrokeColor(color.withAlphaComponent(0.45).cgColor)
            context.setLineWidth(annotation.width)
            context.setLineCap(.square)
            context.setLineJoin(.round)
            context.strokePath()

        case .mosaic:
            guard let path = basePath(annotation) else { return }
            context.addPath(path)
            context.setLineWidth(annotation.width)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.replacePathWithStrokedPath()
            context.clip()
            if let mosaicSource {
                mosaicSource()
            } else {
                context.setFillColor(NSColor.gray.cgColor)
                context.fill(context.boundingBoxOfClipPath)
            }

        case .redact:
            // Unlike mosaic, nothing of the covered pixels survives. No
            // antialiasing, so edges cannot blend with what is underneath.
            guard let path = basePath(annotation) else { return }
            context.setShouldAntialias(false)
            context.setBlendMode(.normal)
            context.setFillColor(CGColor(gray: 0, alpha: 1))
            context.fill(path.boundingBoxOfPath)

        case .text:
            guard let origin = annotation.points.first else { return }
            (annotation.text as NSString).draw(at: origin, withAttributes: textAttributes(for: annotation))

        case .number:
            let rect = numberRect(annotation)
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: rect)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1.5)
            context.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))
            let isLight = annotation.colorIndex == 2 || annotation.colorIndex == 7
            let string = "\(annotation.number)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: annotation.width * 0.55, weight: .bold),
                .foregroundColor: isLight ? NSColor.black : NSColor.white
            ]
            let size = string.size(withAttributes: attributes)
            string.draw(
                at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                withAttributes: attributes
            )
        }
    }

    static func hitTest(_ annotation: Annotation, _ point: CGPoint) -> Bool {
        switch annotation.tool {
        case .text:
            return textBounds(annotation).insetBy(dx: -4, dy: -4).contains(point)
        case .number:
            return numberRect(annotation).insetBy(dx: -3, dy: -3).contains(point)
        case .redact:
            // A filled shape can be picked up anywhere, not only by its edge.
            return bounds(annotation).insetBy(dx: -4, dy: -4).contains(point)
        default:
            guard let path = basePath(annotation) else { return false }
            let tolerance = max(annotation.width, 4) + 8
            let hitPath = path.copy(strokingWithWidth: tolerance, lineCap: .round, lineJoin: .round, miterLimit: 10)
            return hitPath.contains(point)
        }
    }

    static func bounds(_ annotation: Annotation) -> CGRect {
        switch annotation.tool {
        case .text: return textBounds(annotation)
        case .number: return numberRect(annotation)
        case .arrow:
            guard annotation.points.count >= 2 else { return .zero }
            if annotation.arrowStyle == 0 {
                return arrowPath(from: annotation.points[0], to: annotation.points[1], width: annotation.width).boundingBoxOfPath
            }
            let a = annotation.points[0], b = annotation.points[1]
            let pad = annotation.width * 2 + 8
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
                .insetBy(dx: -pad, dy: -pad)
        default:
            guard let path = basePath(annotation) else { return .zero }
            return path.boundingBoxOfPath.insetBy(dx: -annotation.width / 2, dy: -annotation.width / 2)
        }
    }
}

// MARK: - Interaction controller

/// Owns the annotation list and translates mouse input into annotations.
/// The overlay and the long-image editor both host one of these; all points
/// are in the host view's coordinate space.
@MainActor
final class AnnotationController: NSObject, NSTextFieldDelegate {
    weak var hostView: NSView?
    /// Annotations are clamped to this rect (the capture selection).
    var clampRect: CGRect = .zero
    /// Draws the pixellated background in host coordinates. Used by mosaic.
    var mosaicSource: (() -> Void)?
    var onChange: (() -> Void)?

    var tool: AnnotationTool? {
        didSet {
            guard tool != oldValue else { return }
            commitText()
            selectedID = nil
            notify()
        }
    }

    var style = AnnotationStyle.load() {
        didSet {
            guard style != oldValue else { return }
            if let field = textField {
                applyTextStyle(to: field)
            } else if let id = selectedID, let index = index(of: id),
                      annotations[index].style != style {
                pushUndo()
                annotations[index].colorIndex = style.colorIndex
                annotations[index].sizeLevel = style.sizeLevel
                annotations[index].arrowStyle = style.arrowStyle
            }
            notify()
        }
    }

    private(set) var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var working: Annotation?
    private var selectedID: UUID?
    private var interaction: Interaction = .none

    private enum Interaction {
        case none
        case drawing
        case moving(id: UUID, origin: CGPoint, original: Annotation, didPushUndo: Bool)
        case resizing(id: UUID, handle: Int, original: Annotation, didPushUndo: Bool)
    }

    private var textField: NSTextField?
    private var textOrigin: CGPoint = .zero
    private var editingOriginal: Annotation?
    private var isFinishingText = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var hasAnnotations: Bool { !annotations.isEmpty || working != nil || textField != nil }
    var isEditingText: Bool { textField != nil }
    var isInteracting: Bool {
        if case .none = interaction { return false }
        return true
    }

    // MARK: Queries

    func annotation(at point: CGPoint) -> Annotation? {
        annotations.reversed().first { AnnotationRenderer.hitTest($0, point) }
    }

    /// True when the point is on a resize handle of the selected annotation.
    func isOverHandle(_ point: CGPoint) -> Bool {
        textField == nil && handleHit(at: point) != nil
    }

    func cursor(at point: CGPoint) -> NSCursor? {
        if case .moving = interaction { return .closedHand }
        if case .resizing = interaction { return .crosshair }
        if isOverHandle(point) { return .crosshair }
        if annotation(at: point) != nil { return .openHand }
        guard let tool else { return nil }
        return tool == .text ? .iBeam : .crosshair
    }

    // MARK: Mouse

    /// Returns false when the click was not consumed (no tool and nothing hit),
    /// so the host can use it, for example to move the selection.
    @discardableResult
    func mouseDown(at point: CGPoint, clickCount: Int) -> Bool {
        if textField != nil {
            commitText()
            if tool == .text { return true }
        }

        if let handleTarget = handleHit(at: point) {
            let (hit, handle) = handleTarget
            interaction = .resizing(id: hit.id, handle: handle, original: hit, didPushUndo: false)
            notify()
            return true
        }

        if let hit = annotation(at: point) {
            if clickCount >= 2, hit.tool == .text {
                beginEditing(existing: hit)
                return true
            }
            selectedID = hit.id
            interaction = .moving(id: hit.id, origin: point, original: hit, didPushUndo: false)
            notify()
            return true
        }

        selectedID = nil
        guard let tool, clampRect.contains(point) else {
            notify()
            return false
        }

        switch tool {
        case .text:
            textOrigin = point
            beginTextField(text: "")
        case .number:
            pushUndo()
            annotations.append(Annotation(tool: .number, style: style, points: [point], number: nextNumber))
        case .pen, .highlighter, .mosaic:
            working = Annotation(tool: tool, style: style, points: [point])
            interaction = .drawing
        case .rectangle, .ellipse, .arrow, .line, .spotlight, .redact:
            working = Annotation(tool: tool, style: style, points: [point, point])
            interaction = .drawing
        }
        notify()
        return true
    }

    func mouseDragged(to rawPoint: CGPoint, constrain: Bool) {
        switch interaction {
        case .none:
            return
        case .drawing:
            guard var current = working else { return }
            let point = clamp(rawPoint)
            if current.tool.isTwoPointShape, current.points.count == 2 {
                current.points[1] = constrain
                    ? constrained(from: current.points[0], to: point, tool: current.tool)
                    : point
            } else {
                current.points.append(point)
            }
            working = current
        case .moving(let id, let origin, let original, let didPushUndo):
            guard let index = index(of: id) else { return }
            if !didPushUndo {
                pushUndo()
                interaction = .moving(id: id, origin: origin, original: original, didPushUndo: true)
            }
            annotations[index] = original.offset(by: CGSize(width: rawPoint.x - origin.x, height: rawPoint.y - origin.y))
        case .resizing(let id, let handle, let original, let didPushUndo):
            guard let index = index(of: id) else { return }
            if !didPushUndo {
                pushUndo()
                interaction = .resizing(id: id, handle: handle, original: original, didPushUndo: true)
            }
            let point = clamp(rawPoint)
            var updated = original
            switch original.tool {
            case .line, .arrow:
                let anchor = original.points[1 - handle]
                updated.points[handle] = constrain ? constrained(from: anchor, to: point, tool: original.tool) : point
            default:
                let corners = handlePoints(for: original)
                guard corners.count == 4 else { return }
                let opposite = corners[(handle + 2) % 4]
                updated.points = [opposite, constrain ? constrained(from: opposite, to: point, tool: original.tool) : point]
            }
            annotations[index] = updated
        }
        hostView?.needsDisplay = true
    }

    func mouseUp(at point: CGPoint) {
        let finished = interaction
        interaction = .none
        if case .drawing = finished, let current = working {
            working = nil
            if isMeaningful(current) {
                pushUndo()
                annotations.append(current)
            }
        }
        notify()
    }

    // MARK: Editing commands

    @discardableResult
    func deleteSelected() -> Bool {
        guard textField == nil, let id = selectedID, let index = index(of: id) else { return false }
        pushUndo()
        annotations.remove(at: index)
        selectedID = nil
        notify()
        return true
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = previous
        selectedID = nil
        notify()
    }

    func redo() {
        commitText()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        selectedID = nil
        notify()
    }

    func clearSelection() {
        guard selectedID != nil else { return }
        selectedID = nil
        notify()
    }

    // MARK: Drawing

    func draw(includeChrome: Bool) {
        // Spotlight: dim the whole selection except the spotlight rects.
        let spotlights = (annotations + (working.map { [$0] } ?? [])).compactMap { AnnotationRenderer.spotlightRect($0) }
        if !spotlights.isEmpty, let context = NSGraphicsContext.current?.cgContext {
            let area = clampRect.isEmpty ? context.boundingBoxOfClipPath : clampRect
            context.saveGState()
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setFillColor(CGColor(gray: 0, alpha: 0.55))
            context.fill(area)
            context.setBlendMode(.clear)
            for rect in spotlights { context.fill(rect) }
            context.endTransparencyLayer()
            context.restoreGState()
            if includeChrome {
                for rect in spotlights {
                    let outline = NSBezierPath(rect: rect.insetBy(dx: -0.5, dy: -0.5))
                    outline.lineWidth = 1
                    outline.setLineDash([4, 3], count: 2, phase: 0)
                    NSColor.white.withAlphaComponent(0.8).setStroke()
                    outline.stroke()
                }
            }
        }

        for annotation in annotations {
            AnnotationRenderer.draw(annotation, mosaicSource: mosaicSource)
        }
        if let working {
            AnnotationRenderer.draw(working, mosaicSource: mosaicSource)
        }
        guard includeChrome else { return }

        if let id = selectedID, let selected = annotations.first(where: { $0.id == id }),
           !handlePoints(for: selected).isEmpty {
            for handle in handlePoints(for: selected) {
                let box = CGRect(x: handle.x - 4, y: handle.y - 4, width: 8, height: 8)
                let path = NSBezierPath(rect: box)
                NSColor.white.setFill()
                path.fill()
                path.lineWidth = 1.2
                NSColor(srgbRed: 0.16, green: 0.55, blue: 1.0, alpha: 1).setStroke()
                path.stroke()
            }
        } else if let id = selectedID, let selected = annotations.first(where: { $0.id == id }) {
            let rect = AnnotationRenderer.bounds(selected).insetBy(dx: -4, dy: -4)
            let path = NSBezierPath(rect: rect)
            path.lineWidth = 1
            path.setLineDash([4, 3], count: 2, phase: 0)
            NSColor.white.setStroke()
            path.stroke()
            path.setLineDash([4, 3], count: 2, phase: 3.5)
            NSColor.black.withAlphaComponent(0.6).setStroke()
            path.stroke()
        }

        if let field = textField {
            let guide = NSBezierPath(roundedRect: field.frame.insetBy(dx: -3, dy: -2), xRadius: 3, yRadius: 3)
            guide.lineWidth = 1
            guide.setLineDash([5, 3], count: 2, phase: 0)
            AnnotationPalette.color(style.colorIndex).withAlphaComponent(0.9).setStroke()
            guide.stroke()
        }
    }

    // MARK: Text

    private func beginEditing(existing: Annotation) {
        guard let index = index(of: existing.id) else { return }
        pushUndo()
        annotations.remove(at: index)
        selectedID = nil
        editingOriginal = existing
        textOrigin = existing.points.first ?? .zero
        style = existing.style
        beginTextField(text: existing.text)
        notify()
    }

    private func beginTextField(text: String) {
        guard let hostView else { return }
        let fontSize = AnnotationTool.text.lineWidth(level: style.sizeLevel)
        let height = ceil(fontSize * 1.45)
        let field = NSTextField(frame: NSRect(x: textOrigin.x - 2, y: textOrigin.y - 2, width: 160, height: height))
        field.delegate = self
        field.stringValue = text
        field.placeholderString = L10n.enterText
        field.isBordered = false
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.maximumNumberOfLines = 1
        field.lineBreakMode = .byClipping
        applyTextStyle(to: field)
        textField = field
        hostView.addSubview(field)
        hostView.window?.makeFirstResponder(field)
        resizeTextField()
        hostView.needsDisplay = true
    }

    private func applyTextStyle(to field: NSTextField) {
        let fontSize = AnnotationTool.text.lineWidth(level: style.sizeLevel)
        field.font = .systemFont(ofSize: fontSize, weight: .semibold)
        field.textColor = AnnotationPalette.color(style.colorIndex)
        var frame = field.frame
        frame.size.height = ceil(fontSize * 1.45)
        field.frame = frame
        resizeTextField()
    }

    private func resizeTextField() {
        guard let field = textField else { return }
        let attributes: [NSAttributedString.Key: Any] = [.font: field.font ?? NSFont.systemFont(ofSize: 22)]
        // Include marked (IME) text, which isn't in stringValue yet.
        let editing = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
        let measured = (editing as NSString).size(withAttributes: attributes).width + 40
        let maximum = max(80, clampRect.maxX - field.frame.minX)
        field.setFrameSize(NSSize(width: min(max(120, measured), maximum), height: field.frame.height))
        hostView?.needsDisplay = true
    }

    func commitText() {
        guard !isFinishingText, let field = textField else { return }
        isFinishingText = true
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        tearDownTextField(field)
        if !text.isEmpty {
            if editingOriginal == nil { pushUndo() }
            annotations.append(Annotation(tool: .text, style: style, points: [textOrigin], text: text))
        } else if editingOriginal != nil {
            // The text was erased; keep the deletion as the undoable step.
        }
        editingOriginal = nil
        isFinishingText = false
        notify()
    }

    private func cancelText() {
        guard let field = textField else { return }
        isFinishingText = true
        tearDownTextField(field)
        if editingOriginal != nil, let restored = undoStack.popLast() {
            annotations = restored
        }
        editingOriginal = nil
        isFinishingText = false
        notify()
    }

    private func tearDownTextField(_ field: NSTextField) {
        textField = nil
        field.delegate = nil
        field.removeFromSuperview()
        if let hostView { hostView.window?.makeFirstResponder(hostView) }
    }

    func controlTextDidChange(_ notification: Notification) {
        guard (notification.object as? NSTextField) === textField else { return }
        resizeTextField()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitText()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelText()
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        commitText()
    }

    // MARK: Helpers

    /// Resize handles: both ends of a line/arrow, four corners of a
    /// rectangle/ellipse. Other annotations can only be moved.
    private func handlePoints(for annotation: Annotation) -> [CGPoint] {
        guard annotation.points.count >= 2 else { return [] }
        let a = annotation.points[0]
        let b = annotation.points[1]
        switch annotation.tool {
        case .line, .arrow:
            return [a, b]
        case .rectangle, .ellipse, .spotlight, .redact:
            let minX = min(a.x, b.x), maxX = max(a.x, b.x)
            let minY = min(a.y, b.y), maxY = max(a.y, b.y)
            return [
                CGPoint(x: minX, y: minY),
                CGPoint(x: maxX, y: minY),
                CGPoint(x: maxX, y: maxY),
                CGPoint(x: minX, y: maxY)
            ]
        default:
            return []
        }
    }

    private func handleHit(at point: CGPoint) -> (Annotation, Int)? {
        guard let id = selectedID, let selected = annotations.first(where: { $0.id == id }) else { return nil }
        for (index, handle) in handlePoints(for: selected).enumerated()
        where hypot(handle.x - point.x, handle.y - point.y) <= 7 {
            return (selected, index)
        }
        return nil
    }

    private var nextNumber: Int {
        (annotations.filter { $0.tool == .number }.map(\.number).max() ?? 0) + 1
    }

    private func index(of id: UUID) -> Int? {
        annotations.firstIndex { $0.id == id }
    }

    private func pushUndo() {
        undoStack.append(annotations)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    private func notify() {
        hostView?.needsDisplay = true
        onChange?()
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        guard !clampRect.isEmpty else { return point }
        return CGPoint(
            x: min(max(point.x, clampRect.minX), clampRect.maxX),
            y: min(max(point.y, clampRect.minY), clampRect.maxY)
        )
    }

    private func isMeaningful(_ annotation: Annotation) -> Bool {
        if annotation.tool.isTwoPointShape {
            guard annotation.points.count >= 2 else { return false }
            return hypot(annotation.points[1].x - annotation.points[0].x,
                         annotation.points[1].y - annotation.points[0].y) > 3
        }
        return !annotation.points.isEmpty
    }

    private func constrained(from start: CGPoint, to end: CGPoint, tool: AnnotationTool) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        switch tool {
        case .rectangle, .ellipse, .spotlight, .redact:
            let side = max(abs(dx), abs(dy))
            return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
        default:
            let length = hypot(dx, dy)
            let step = CGFloat.pi / 4
            let angle = (atan2(dy, dx) / step).rounded() * step
            return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
        }
    }
}
