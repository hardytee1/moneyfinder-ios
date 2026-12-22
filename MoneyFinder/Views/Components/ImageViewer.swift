import SwiftUI
import UIKit

/// A full-screen image. Pinch or double-tap to zoom. Rotating and cropping, where allowed, change `edit`.
struct ImageViewer: View {
    enum Tools: Equatable {
        /// Zoom only.
        case none
        /// Rotate and crop appear after Edit is tapped.
        case afterEditButton
        /// Rotate and crop are in the toolbar right away.
        case immediate
    }

    let source: Data
    @Binding var edit: ImageEdit
    var tools: Tools
    /// Opens straight into cropping, and closes once that's finished.
    var startsCropping = false

    @Environment(\.dismiss) private var dismiss
    @State private var shown: UIImage?
    @State private var unreadable = false
    /// The upright, unedited image that cropping starts from.
    @State private var upright: CGImage?
    /// The edit in progress, while editing.
    @State private var working: ImageEdit?
    /// `upright` turned as `working` says.
    @State private var editingImage: UIImage?
    @State private var startedCropping = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle(working == nil ? "Image" : "Edit Image")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
        }
        .interactiveDismissDisabled(working != nil)
        .task(id: ImageRendering(data: source, edit: edit)) {
            shown = await AttachmentImage.renderedImage(source, edit: edit, maxPixelSize: 3000)
            unreadable = shown == nil
        }
        .task(id: source) {
            let source = source
            upright = await Task.detached(priority: .userInitiated) {
                AttachmentImage.rendered(source, maxPixelSize: AttachmentImage.maxPixelSize)
            }.value
            if startsCropping, !startedCropping {
                startedCropping = true
                beginEditing()
            }
        }
        .holdsIncomingCaptures()
    }

    @ViewBuilder private var content: some View {
        if working != nil {
            if let editingImage {
                CropArea(image: editingImage, crop: Binding(
                    get: { working?.crop ?? ImageEdit.wholeImage },
                    set: { working?.crop = $0 }))
            } else {
                ProgressView()
            }
        } else if let shown {
            ZoomableImage(image: shown)
        } else if unreadable {
            ContentUnavailableView("Image Unavailable", systemImage: "photo",
                                   description: Text("This image couldn’t be read."))
        } else {
            ProgressView()
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if working != nil {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { finishEditing(keep: false) }.accessibilityIdentifier("cancelImageEdit")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { finishEditing(keep: true) }.accessibilityIdentifier("doneImageEdit")
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Rotate Left", systemImage: "rotate.left") { rotateWorking() }
                    .accessibilityIdentifier("rotateImage")
                Spacer()
                Button("Reset") { resetWorking() }
                    .disabled(working?.isIdentity ?? true)
                    .accessibilityIdentifier("resetImageEdit")
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { dismiss() }.accessibilityIdentifier("closeImage")
            }
            if tools == .afterEditButton {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { beginEditing() }
                        .disabled(upright == nil)
                        .accessibilityIdentifier("editImage")
                }
            } else if tools == .immediate {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("Rotate Left", systemImage: "rotate.left") { edit.rotateLeft() }
                        .accessibilityIdentifier("rotateImage")
                    Spacer()
                    Button("Crop", systemImage: "crop") { beginEditing() }
                        .disabled(upright == nil)
                        .accessibilityIdentifier("cropImage")
                }
            }
        }
    }

    private func beginEditing() {
        guard tools != .none, let upright else { return }
        var start = edit
        start.crop = edit.validCrop
        working = start
        editingImage = AttachmentImage.rotated(upright, quarterTurnsLeft: start.turns).map { UIImage(cgImage: $0) }
    }

    private func rotateWorking() {
        guard let upright else { return }
        working?.rotateLeft()
        editingImage = AttachmentImage.rotated(upright, quarterTurnsLeft: working?.turns ?? 0).map { UIImage(cgImage: $0) }
    }

    private func resetWorking() {
        working = ImageEdit()
        editingImage = upright.map { UIImage(cgImage: $0) }
    }

    private func finishEditing(keep: Bool) {
        if keep, var result = working {
            result.crop = result.validCrop
            edit = result
        }
        working = nil
        editingImage = nil
        if startsCropping { dismiss() }
    }
}

/// What a rendered preview depends on.
struct ImageRendering: Hashable {
    let data: Data
    let edit: ImageEdit
}

extension AttachmentImage {
    /// `rendered`, off the main thread, for display.
    static func renderedImage(_ data: Data, edit: ImageEdit, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            rendered(data, edit: edit, maxPixelSize: maxPixelSize).map { UIImage(cgImage: $0) }
        }.value
    }
}

extension UIImage {
    /// For VoiceOver, and so tests can see a rotation.
    var shapeDescription: String {
        if size.width > size.height * 1.02 { return "Landscape" }
        if size.height > size.width * 1.02 { return "Portrait" }
        return "Square"
    }
}

// MARK: - Zoom

/// Pinch, pan and double-tap zoom, using the system scroll view.
struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomingImageView { ZoomingImageView() }
    func updateUIView(_ view: ZoomingImageView, context: Context) { view.image = image }
}

final class ZoomingImageView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var fittedSize = CGSize.zero

    var image: UIImage? {
        get { imageView.image }
        set {
            guard newValue !== imageView.image else { return }
            imageView.image = newValue
            fittedSize = .zero
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = 1
        maximumZoomScale = 6
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        addSubview(imageView)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        isAccessibilityElement = true
        accessibilityTraits = [.image, .adjustable]
        accessibilityLabel = "Image"
        accessibilityHint = "Swipe up or down to zoom."
        accessibilityIdentifier = "imageViewer"
        updateAccessibilityValue()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != fittedSize else { return }
        fittedSize = bounds.size
        fit()
    }

    private func fit() {
        zoomScale = 1
        guard let size = image?.size, size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let fitted = CGSize(width: size.width * scale, height: size.height * scale)
        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        centerContent()
        contentOffset = CGPoint(x: -contentInset.left, y: -contentInset.top)
        updateAccessibilityValue()
    }

    /// Keeps an image smaller than the screen in the middle.
    private func centerContent() {
        let x = max((bounds.width - contentSize.width) / 2, 0)
        let y = max((bounds.height - contentSize.height) / 2, 0)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        updateAccessibilityValue()
    }

    @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
        guard zoomScale <= minimumZoomScale else {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        let point = tap.location(in: imageView)
        let scale: CGFloat = 3
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }

    override func accessibilityIncrement() { setZoomScale(min(zoomScale + 1, maximumZoomScale), animated: true) }
    override func accessibilityDecrement() { setZoomScale(max(zoomScale - 1, minimumZoomScale), animated: true) }

    private func updateAccessibilityValue() {
        accessibilityValue = "\(Int((zoomScale * 100).rounded()))%"
    }
}

// MARK: - Crop

/// The image with a crop frame on top. Drag the frame to move it, or a corner or edge to resize it.
struct CropArea: View {
    let image: UIImage
    @Binding var crop: CGRect
    @State private var dragStart: CGRect?

    var body: some View {
        GeometryReader { geometry in
            let area = Self.fitted(image.size, in: CGRect(origin: .zero, size: geometry.size).insetBy(dx: 28, dy: 28))
            if area.width > 0, area.height > 0 {
                let frame = CGRect(x: area.minX + crop.minX * area.width, y: area.minY + crop.minY * area.height,
                                   width: crop.width * area.width, height: crop.height * area.height)
                // At least 56 points each way, so the handles stay apart.
                let minimum = CGSize(width: min(1, 56 / area.width), height: min(1, 56 / area.height))
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: area.width, height: area.height)
                        .position(x: area.midX, y: area.midY)
                        .accessibilityHidden(true)
                    Path { $0.addRect(area); $0.addRect(frame) }
                        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                        .allowsHitTesting(false)
                    grid(in: frame)
                    Rectangle()
                        .strokeBorder(Color.white, lineWidth: 1.5)
                        .contentShape(Rectangle())
                        .frame(width: frame.width, height: frame.height)
                        .gesture(drag(in: area.size) { CropHandle.moved($0, by: $1) })
                        .accessibilityElement()
                        .accessibilityLabel("Crop area")
                        .accessibilityValue("\(Int((crop.width * 100).rounded()))% wide, \(Int((crop.height * 100).rounded()))% tall")
                        .accessibilityHint("Swipe up or down to make it larger or smaller.")
                        .accessibilityAdjustableAction { direction in
                            let step: CGFloat = direction == .increment ? -0.025 : 0.025
                            let next = crop.insetBy(dx: step, dy: step).intersection(ImageEdit.wholeImage)
                            if next.width >= minimum.width, next.height >= minimum.height { crop = next }
                        }
                        .accessibilityIdentifier("cropArea")
                        .position(x: frame.midX, y: frame.midY)
                    ForEach(CropHandle.allCases, id: \.self) { handle in
                        HandleMark(handle: handle)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .gesture(drag(in: area.size) { handle.resized($0, by: $1, minimum: minimum) })
                            .accessibilityElement()
                            .accessibilityLabel(handle.title)
                            .accessibilityHint("Swipe up to move it out, or down to move it in.")
                            .accessibilityAdjustableAction { direction in
                                crop = handle.resized(crop, outward: direction == .increment ? 0.05 : -0.05, minimum: minimum)
                            }
                            .accessibilityIdentifier("cropHandle.\(handle)")
                            .position(handle.point(in: frame))
                    }
                }
            }
        }
    }

    private func grid(in frame: CGRect) -> some View {
        Path { path in
            for third in [CGFloat(1) / 3, CGFloat(2) / 3] {
                let x = frame.minX + frame.width * third, y = frame.minY + frame.height * third
                path.move(to: CGPoint(x: x, y: frame.minY))
                path.addLine(to: CGPoint(x: x, y: frame.maxY))
                path.move(to: CGPoint(x: frame.minX, y: y))
                path.addLine(to: CGPoint(x: frame.maxX, y: y))
            }
        }
        .stroke(Color.white.opacity(0.6), lineWidth: 0.5)
        .allowsHitTesting(false)
    }

    /// The translation arrives as a fraction of the image, so the crop doesn't depend on the screen. It's measured
    /// on the screen: a handle moves with the finger, so its own coordinates would undercount the drag.
    private func drag(in size: CGSize, change: @escaping (CGRect, CGSize) -> CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let start = dragStart ?? crop
                if dragStart == nil { dragStart = crop }
                crop = change(start, CGSize(width: value.translation.width / size.width,
                                            height: value.translation.height / size.height))
            }
            .onEnded { _ in dragStart = nil }
    }

    static func fitted(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2, width: width, height: height)
    }
}

private struct HandleMark: View {
    let handle: CropHandle

    var body: some View {
        Group {
            if handle.isCorner {
                Circle().fill(Color.white).frame(width: 14, height: 14)
            } else if handle.movesTop || handle.movesBottom {
                Capsule().fill(Color.white).frame(width: 26, height: 5)
            } else {
                Capsule().fill(Color.white).frame(width: 5, height: 26)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 1)
    }
}

/// A corner or edge of the crop frame. All values are fractions of the image.
enum CropHandle: CaseIterable, Hashable {
    case top, bottom, leading, trailing, topLeading, topTrailing, bottomLeading, bottomTrailing

    var movesLeft: Bool { [.leading, .topLeading, .bottomLeading].contains(self) }
    var movesRight: Bool { [.trailing, .topTrailing, .bottomTrailing].contains(self) }
    var movesTop: Bool { [.top, .topLeading, .topTrailing].contains(self) }
    var movesBottom: Bool { [.bottom, .bottomLeading, .bottomTrailing].contains(self) }
    var isCorner: Bool { (movesLeft || movesRight) && (movesTop || movesBottom) }

    var title: String {
        switch self {
        case .top: "Top edge"
        case .bottom: "Bottom edge"
        case .leading: "Left edge"
        case .trailing: "Right edge"
        case .topLeading: "Top left corner"
        case .topTrailing: "Top right corner"
        case .bottomLeading: "Bottom left corner"
        case .bottomTrailing: "Bottom right corner"
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        CGPoint(x: movesLeft ? rect.minX : movesRight ? rect.maxX : rect.midX,
                y: movesTop ? rect.minY : movesBottom ? rect.maxY : rect.midY)
    }

    /// The crop after dragging this handle. It stays inside the image and at least `minimum` in size.
    func resized(_ rect: CGRect, by delta: CGSize, minimum: CGSize) -> CGRect {
        var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        if movesLeft { minX = max(0, min(rect.minX + delta.width, rect.maxX - minimum.width)) }
        if movesRight { maxX = min(1, max(rect.maxX + delta.width, rect.minX + minimum.width)) }
        if movesTop { minY = max(0, min(rect.minY + delta.height, rect.maxY - minimum.height)) }
        if movesBottom { maxY = min(1, max(rect.maxY + delta.height, rect.minY + minimum.height)) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Moves this handle away from the middle by `step`, or toward it when `step` is negative.
    func resized(_ rect: CGRect, outward step: CGFloat, minimum: CGSize) -> CGRect {
        resized(rect, by: CGSize(width: movesLeft ? -step : movesRight ? step : 0,
                                 height: movesTop ? -step : movesBottom ? step : 0), minimum: minimum)
    }

    /// The crop moved as a whole, kept inside the image.
    static func moved(_ rect: CGRect, by delta: CGSize) -> CGRect {
        CGRect(x: min(max(0, rect.minX + delta.width), 1 - rect.width),
               y: min(max(0, rect.minY + delta.height), 1 - rect.height),
               width: rect.width, height: rect.height)
    }
}
