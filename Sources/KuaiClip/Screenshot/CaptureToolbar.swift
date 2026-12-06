import SwiftUI
import AppKit

enum CaptureToolbarAction {
    case undo, redo, ocr, scrollCapture, pin, share, preview, save, cancel, copy
}

/// Mirrors `AnnotationController` state for the SwiftUI toolbar and routes
/// button presses back to whoever hosts the toolbar.
@MainActor
final class CaptureToolbarModel: ObservableObject {
    @Published var tool: AnnotationTool?
    @Published var style = AnnotationStyle()
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var hasAnnotations = false

    var showsScrollCapture = true
    /// The overlay shows Pin as a round button at the selection's corner.
    var showsPin = true
    var onSelectTool: ((AnnotationTool?) -> Void)?
    var onStyleChange: ((AnnotationStyle) -> Void)?
    var onAction: ((CaptureToolbarAction) -> Void)?
    /// Called after the options row appears or disappears.
    var onLayoutChange: (() -> Void)?

    func sync(from controller: AnnotationController) {
        let toolChanged = tool != controller.tool
        if toolChanged { tool = controller.tool }
        if style != controller.style { style = controller.style }
        if canUndo != controller.canUndo { canUndo = controller.canUndo }
        if canRedo != controller.canRedo { canRedo = controller.canRedo }
        if hasAnnotations != controller.hasAnnotations { hasAnnotations = controller.hasAnnotations }
        if toolChanged {
            DispatchQueue.main.async { [weak self] in self?.onLayoutChange?() }
        }
    }
}

struct CaptureToolbar: View {
    @ObservedObject var model: CaptureToolbarModel
    @AppStorage("appearanceMode") private var appearanceMode = "light"

    private var theme: AppTheme { AppTheme(appearanceMode) }

    var body: some View {
        VStack(alignment: .center, spacing: -4) {
            mainRow
            if let tool = model.tool, tool.hasOptions {
                optionsRow(for: tool)
            }
        }
        .fixedSize()
        .preferredColorScheme(theme.colorScheme)
    }

    /// Xnip-style floating capsule: tools, undo/redo, cancel, then outputs
    /// with Copy last.
    private var mainRow: some View {
        HStack(spacing: 2) {
            ForEach(AnnotationTool.allCases) { tool in
                toolButton(tool)
            }
            separator
            iconButton("arrow.uturn.backward", help: L10n.undo, enabled: model.canUndo) {
                model.onAction?(.undo)
            }
            iconButton("arrow.uturn.forward", help: L10n.redo, enabled: model.canRedo) {
                model.onAction?(.redo)
            }
            separator
            iconButton("xmark", help: L10n.cancel, tint: .red) {
                model.onAction?(.cancel)
            }
            iconButton("eye", help: L10n.screenshotOpenInPreview) {
                model.onAction?(.preview)
            }
            iconButton("text.viewfinder", help: L10n.ocrAction) {
                model.onAction?(.ocr)
            }
            if model.showsScrollCapture {
                iconButton("scroll", help: L10n.screenshotScrollCapture, enabled: !model.hasAnnotations) {
                    model.onAction?(.scrollCapture)
                }
            }
            if model.showsPin {
                iconButton("pin", help: L10n.screenshotPin) {
                    model.onAction?(.pin)
                }
            }
            iconButton("square.and.arrow.up", help: L10n.screenshotShare) {
                model.onAction?(.share)
            }
            iconButton("square.and.arrow.down", help: L10n.screenshotSave) {
                model.onAction?(.save)
            }
            iconButton("doc.on.doc", help: L10n.copy, tint: theme.accent) {
                model.onAction?(.copy)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(capsuleBackground)
        .padding(10) // room for the shadow inside the hosting view
    }

    private func optionsRow(for tool: AnnotationTool) -> some View {
        HStack(spacing: 8) {
            ForEach(0..<3, id: \.self) { level in
                let diameter: CGFloat = [6, 10, 14][level]
                let selected = model.style.sizeLevel == level
                Button {
                    var style = model.style
                    style.sizeLevel = level
                    model.onStyleChange?(style)
                } label: {
                    Circle()
                        .fill(tool.usesColor ? Color(nsColor: AnnotationPalette.color(model.style.colorIndex)) : theme.foreground.opacity(0.7))
                        .frame(width: diameter, height: diameter)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(selected ? theme.accent.opacity(0.18) : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if tool == .arrow {
                Divider().frame(height: 18)
                ForEach(0..<4, id: \.self) { arrowStyle in
                    let selected = model.style.arrowStyle == arrowStyle
                    Button {
                        var style = model.style
                        style.arrowStyle = arrowStyle
                        model.onStyleChange?(style)
                    } label: {
                        ArrowStylePreview(style: arrowStyle, color: theme.foreground)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(selected ? theme.accent.opacity(0.18) : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if tool.usesColor {
                Divider().frame(height: 18)
                ForEach(AnnotationPalette.colors.indices, id: \.self) { index in
                    let selected = model.style.colorIndex == index
                    Button {
                        var style = model.style
                        style.colorIndex = index
                        model.onStyleChange?(style)
                    } label: {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color(nsColor: AnnotationPalette.colors[index]))
                            .frame(width: 16, height: 16)
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .stroke(Color.primary.opacity(0.25), lineWidth: 0.5)
                            )
                            .padding(2)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(selected ? theme.accent : .clear, lineWidth: 2)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 38)
        .background(capsuleBackground)
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
    }

    private var barFill: Color {
        theme.colorScheme == .dark ? Color(white: 0.17) : .white
    }

    private var capsuleBackground: some View {
        Capsule(style: .continuous)
            .fill(barFill)
            .overlay(Capsule(style: .continuous).stroke(Color.black.opacity(0.08), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.28), radius: 10, y: 3)
    }

    private var separator: some View {
        Rectangle()
            .fill(theme.foreground.opacity(0.15))
            .frame(width: 1, height: 22)
            .padding(.horizontal, 6)
    }

    private func toolButton(_ tool: AnnotationTool) -> some View {
        let selected = model.tool == tool
        return Button {
            model.onSelectTool?(selected ? nil : tool)
        } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: 17, weight: .regular))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? theme.accent : theme.foreground)
        .background(
            Circle()
                .fill(selected ? theme.accent.opacity(0.16) : .clear)
        )
        .help("\(tool.title) (\(tool.shortcutKey.uppercased()))")
    }

    private func iconButton(
        _ symbol: String,
        help: String,
        enabled: Bool = true,
        tint: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: tint == nil ? .regular : .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint ?? theme.foreground)
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .help(help)
    }
}

/// Tiny icon for one of the four arrow styles.
private struct ArrowStylePreview: View {
    let style: Int
    let color: Color

    var body: some View {
        Canvas { context, size in
            let start = CGPoint(x: 5, y: size.height - 5)
            let end = CGPoint(x: size.width - 5, y: 5)
            let shaft = Path { path in
                path.move(to: start)
                path.addLine(to: end)
            }
            func head(at tip: CGPoint, from: CGPoint) -> Path {
                let dx = tip.x - from.x, dy = tip.y - from.y
                let length = max(hypot(dx, dy), 0.001)
                let ux = dx / length, uy = dy / length
                let base = CGPoint(x: tip.x - ux * 6, y: tip.y - uy * 6)
                return Path { path in
                    path.move(to: tip)
                    path.addLine(to: CGPoint(x: base.x - uy * 3.5, y: base.y + ux * 3.5))
                    path.addLine(to: CGPoint(x: base.x + uy * 3.5, y: base.y - ux * 3.5))
                    path.closeSubpath()
                }
            }
            switch style {
            case 1:
                context.stroke(shaft, with: .color(color), lineWidth: 1.5)
                let wings = Path { path in
                    path.move(to: CGPoint(x: end.x - 6, y: end.y))
                    path.addLine(to: end)
                    path.addLine(to: CGPoint(x: end.x, y: end.y + 6))
                }
                context.stroke(wings, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            case 2:
                context.stroke(shaft, with: .color(color), lineWidth: 1.5)
                context.fill(head(at: end, from: start), with: .color(color))
            case 3:
                context.stroke(shaft, with: .color(color), lineWidth: 1.5)
                context.fill(head(at: end, from: start), with: .color(color))
                context.fill(head(at: start, from: end), with: .color(color))
            default:
                let taper = Path { path in
                    path.move(to: CGPoint(x: start.x - 0.5, y: start.y - 0.5))
                    path.addLine(to: CGPoint(x: end.x - 7, y: end.y + 3))
                    path.addLine(to: CGPoint(x: end.x - 9, y: end.y + 1))
                    path.addLine(to: end)
                    path.addLine(to: CGPoint(x: end.x - 1, y: end.y + 9))
                    path.addLine(to: CGPoint(x: end.x - 3, y: end.y + 7))
                    path.addLine(to: CGPoint(x: start.x + 0.5, y: start.y + 0.5))
                    path.closeSubpath()
                }
                context.fill(taper, with: .color(color))
            }
        }
    }
}

/// Round pin button shown at the top-right corner of the selection, as in Xnip.
struct PinCornerButton: View {
    let action: () -> Void
    @AppStorage("appearanceMode") private var appearanceMode = "light"

    var body: some View {
        let theme = AppTheme(appearanceMode)
        Button(action: action) {
            Image(systemName: "pin.fill")
                .font(.system(size: 13, weight: .semibold))
                .rotationEffect(.degrees(45))
                .foregroundStyle(theme.foreground)
                .frame(width: 30, height: 30)
                .background(
                    Circle()
                        .fill(theme.colorScheme == .dark ? Color(white: 0.17) : .white)
                        .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(L10n.screenshotPin)
        .padding(8)
        .preferredColorScheme(theme.colorScheme)
    }
}
