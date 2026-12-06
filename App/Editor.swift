import AppKit
import SwiftUI
import CoreImage.CIFilterBuiltins

// MARK: - Model

enum EditTool: String, CaseIterable, Identifiable {
    case arrow = "Arrow", rect = "Box", pen = "Pen", highlight = "Highlight", text = "Text", blur = "Blur", crop = "Crop"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .pen: return "scribble"
        case .highlight: return "highlighter"
        case .text: return "textformat"
        case .blur: return "eye.slash"
        case .crop: return "crop"
        }
    }
}

/// One annotation. Points are in image pixel coordinates (top-left origin).
struct Mark: Identifiable {
    let id = UUID()
    var tool: EditTool
    var points: [CGPoint]
    var color: Color
    var text: String = ""

    var rect: CGRect {
        guard let a = points.first, let b = points.last else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}

final class EditorModel: ObservableObject {
    let url: URL
    let image: NSImage
    let pixelSize: CGSize
    let pixelated: NSImage
    @Published var marks: [Mark] = []
    @Published var crop: CGRect?
    @Published var tool: EditTool = .arrow
    @Published var color: Color = .red
    @Published var text = "Text"
    @Published var toast = ""

    init?(url: URL) {
        guard let img = NSImage(contentsOf: url),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        self.url = url
        self.pixelSize = CGSize(width: cg.width, height: cg.height)
        self.image = NSImage(cgImage: cg, size: pixelSize)
        // Pixelated copy, drawn clipped wherever a Blur mark is.
        let ci = CIImage(cgImage: cg)
        let f = CIFilter.pixellate()
        f.inputImage = ci
        f.scale = Float(max(pixelSize.width, pixelSize.height) / 80)
        f.center = .zero
        let ctx = CIContext()
        if let out = f.outputImage?.cropped(to: ci.extent), let pcg = ctx.createCGImage(out, from: ci.extent) {
            pixelated = NSImage(cgImage: pcg, size: pixelSize)
        } else {
            pixelated = image
        }
    }

    func undo() {
        if !marks.isEmpty { marks.removeLast() } else { crop = nil }
    }

    /// Renders image + marks at full resolution, applying the crop.
    @MainActor func render() -> NSImage? {
        let view = EditorCanvas(model: self, scale: 1, showCropShade: false)
            .frame(width: pixelSize.width, height: pixelSize.height)
        let r = ImageRenderer(content: view)
        r.scale = 1
        guard var cg = r.cgImage else { return nil }
        if let c = crop, c.width > 4, c.height > 4, let cropped = cg.cropping(to: c.integral) { cg = cropped }
        return NSImage(cgImage: cg, size: CGSize(width: cg.width, height: cg.height))
    }

    @MainActor func copy() {
        guard let img = render() else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        toast = "Copied"
        Haptics.tick()
    }

    @MainActor func saveCopy() {
        guard let img = render(), let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        let base = url.deletingPathExtension().lastPathComponent
        let out = url.deletingLastPathComponent().appendingPathComponent("\(base) edited.png")
        try? png.write(to: out)
        ScreenshotStore.copy(out)
        ScreenshotStore.shared.reload()
        toast = "Saved & copied"
        Haptics.tick()
    }
}

// MARK: - Drawing

/// Draws the screenshot and its marks. `scale` maps image pixels to view points.
struct EditorCanvas: View {
    @ObservedObject var model: EditorModel
    var scale: CGFloat
    var showCropShade = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(nsImage: model.image).resizable()
            ForEach(model.marks) { m in markView(m) }
            if showCropShade, let c = model.crop { cropShade(c) }
        }
    }

    @ViewBuilder private func markView(_ m: Mark) -> some View {
        let r = m.rect.applying(.init(scaleX: scale, y: scale))
        let lw = max(2, 4 * scale * model.pixelSize.width / 1600)
        switch m.tool {
        case .rect:
            Rectangle().strokeBorder(m.color, lineWidth: lw)
                .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        case .highlight:
            Rectangle().fill(m.color.opacity(0.35))
                .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
        case .blur:
            Image(nsImage: model.pixelated).resizable()
                .frame(width: model.pixelSize.width * scale, height: model.pixelSize.height * scale)
                .mask(alignment: .topLeading) {
                    Rectangle().frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
                }
        case .pen:
            Path { p in
                p.addLines(m.points.map { CGPoint(x: $0.x * scale, y: $0.y * scale) })
            }
            .stroke(m.color, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        case .arrow:
            ArrowShape(from: CGPoint(x: (m.points.first?.x ?? 0) * scale, y: (m.points.first?.y ?? 0) * scale),
                       to: CGPoint(x: (m.points.last?.x ?? 0) * scale, y: (m.points.last?.y ?? 0) * scale),
                       head: lw * 4)
                .stroke(m.color, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))
        case .text:
            Text(m.text)
                .font(.system(size: max(12, 28 * scale * model.pixelSize.width / 1600), weight: .bold))
                .foregroundStyle(m.color)
                .padding(4)
                .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 4))
                .offset(x: (m.points.first?.x ?? 0) * scale, y: (m.points.first?.y ?? 0) * scale)
        case .crop:
            EmptyView()
        }
    }

    private func cropShade(_ c: CGRect) -> some View {
        let r = c.applying(.init(scaleX: scale, y: scale))
        let full = CGRect(origin: .zero, size: CGSize(width: model.pixelSize.width * scale, height: model.pixelSize.height * scale))
        return Path { p in p.addRect(full); p.addRect(r) }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .overlay(alignment: .topLeading) {
                Rectangle().strokeBorder(.white, style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                    .frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            }
    }
}

struct ArrowShape: Shape {
    var from: CGPoint, to: CGPoint, head: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: from); p.addLine(to: to)
        let angle = atan2(to.y - from.y, to.x - from.x)
        for d in [CGFloat.pi * 0.82, -CGFloat.pi * 0.82] {
            p.move(to: to)
            p.addLine(to: CGPoint(x: to.x + head * cos(angle + d), y: to.y + head * sin(angle + d)))
        }
        return p
    }
}

// MARK: - Editor UI

struct EditorView: View {
    @ObservedObject var model: EditorModel
    var close: () -> Void
    @State private var drawing: Mark?
    private let colors: [Color] = [.red, .yellow, .green, Color(red: 0.25, green: 0.6, blue: 1), .white]

    var body: some View {
        VStack(spacing: 10) {
            toolbar
            GeometryReader { g in
                let s = min(g.size.width / model.pixelSize.width, g.size.height / model.pixelSize.height)
                let size = CGSize(width: model.pixelSize.width * s, height: model.pixelSize.height * s)
                ZStack(alignment: .topLeading) {
                    EditorCanvas(model: model, scale: s)
                    if let d = drawing { EditorCanvas(model: preview(d), scale: s, showCropShade: false).allowsHitTesting(false) }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
                .contentShape(Rectangle())
                .gesture(drag(scale: s))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            footer
        }
        .padding(14)
        .frame(minWidth: 760, minHeight: 520)
        .background(FrostedBackground(material: .hudWindow).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    /// Temporary model showing the in-progress mark only.
    private func preview(_ d: Mark) -> EditorModel {
        let m = model
        let temp = EditorModelPreview.shared(for: m)
        temp.marks = [d]
        return temp
    }

    private func drag(scale s: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                let p = CGPoint(x: v.location.x / s, y: v.location.y / s)
                if drawing == nil {
                    let start = CGPoint(x: v.startLocation.x / s, y: v.startLocation.y / s)
                    drawing = Mark(tool: model.tool, points: [start], color: model.color, text: model.text)
                }
                if model.tool == .pen { drawing?.points.append(p) }
                else if drawing!.points.count == 1 { drawing?.points.append(p) }
                else { drawing?.points[1] = p }
            }
            .onEnded { _ in
                guard let d = drawing else { return }
                drawing = nil
                if d.tool == .crop { model.crop = d.rect; return }
                if d.tool == .text || d.rect.width > 3 || d.rect.height > 3 || d.points.count > 2 {
                    model.marks.append(d)
                }
            }
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            ForEach(EditTool.allCases) { t in
                SelectPill(title: t.rawValue, icon: t.icon, selected: model.tool == t, tint: .white) { model.tool = t }
            }
            if model.tool == .text {
                TextField("Text", text: $model.text)
                    .textFieldStyle(.roundedBorder).frame(width: 140)
            }
            Spacer()
            ForEach(colors.indices, id: \.self) { i in
                Button { model.color = colors[i] } label: {
                    Circle().fill(colors[i]).frame(width: 20, height: 20)
                        .overlay(Circle().strokeBorder(.white, lineWidth: model.color == colors[i] ? 2.5 : 0).padding(-3))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour \(i + 1)")
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Button { model.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .buttonStyle(PillButtonStyle()).keyboardShortcut("z", modifiers: .command)
            Text(model.toast).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.green)
            Spacer()
            Button("Cancel", action: close).buttonStyle(PillButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button("Copy") { model.copy() }.buttonStyle(PillButtonStyle())
                .keyboardShortcut("c", modifiers: .command)
            Button("Save copy") { model.saveCopy() }.buttonStyle(PillButtonStyle())
                .keyboardShortcut("s", modifiers: .command)
            Button("Done") { model.saveCopy(); close() }
                .buttonStyle(PillButtonStyle(fill: Theme.accent, fg: .black))
                .keyboardShortcut(.defaultAction)
        }
    }
}

/// Holds one reusable preview model per editor so drawing doesn't reload the image.
enum EditorModelPreview {
    private static var cache: [URL: EditorModel] = [:]
    static func shared(for m: EditorModel) -> EditorModel {
        if let c = cache[m.url] { return c }
        let c = EditorModel(url: m.url) ?? m
        cache[m.url] = c
        return c
    }
}

// MARK: - Window

final class EditorWindow: NSObject, NSWindowDelegate {
    private static var open: [EditorWindow] = []
    private var window: NSWindow?

    static func show(_ url: URL) {
        guard let model = EditorModel(url: url) else { return }
        let ed = EditorWindow()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.title = "Edit screenshot"
        w.isReleasedWhenClosed = false
        w.delegate = ed
        w.contentView = NSHostingView(rootView: EditorView(model: model) { [weak w] in w?.close() })
        w.center()
        w.level = .floating
        ed.window = w
        open.append(ed)
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Self.open.removeAll { $0 === self }
    }
}
