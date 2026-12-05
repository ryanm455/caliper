import CoreGraphics
import Foundation

/// Bidirectional coordinate transform between image pixel coordinates (top-left origin)
/// and SwiftUI/AppKit canvas view coordinates (top-left origin).
public struct ViewportTransform: Equatable, Sendable {
    public var imageSize: CGSize
    public var canvasSize: CGSize
    /// Scale factor: 1.0 means 1 image pixel equals 1 view point.
    public var zoom: CGFloat
    /// Pan offset in view points relative to the centered image position.
    public var panOffset: CGSize

    public static let minZoom: CGFloat = 0.08
    public static let maxZoom: CGFloat = 24.0

    public init(
        imageSize: CGSize,
        canvasSize: CGSize,
        zoom: CGFloat = 1.0,
        panOffset: CGSize = .zero
    ) {
        self.imageSize = imageSize
        self.canvasSize = canvasSize
        self.zoom = max(Self.minZoom, min(Self.maxZoom, zoom))
        self.panOffset = panOffset
    }

    /// The top-left origin of the rendered image in view coordinates.
    public var imageOriginInView: CGPoint {
        let scaledW = imageSize.width * zoom
        let scaledH = imageSize.height * zoom
        return CGPoint(
            x: (canvasSize.width - scaledW) * 0.5 + panOffset.width,
            y: (canvasSize.height - scaledH) * 0.5 + panOffset.height
        )
    }

    /// Bounding rectangle of the rendered image in view coordinates.
    public var imageRectInView: CGRect {
        CGRect(
            origin: imageOriginInView,
            size: CGSize(width: imageSize.width * zoom, height: imageSize.height * zoom)
        )
    }

    /// Converts an image pixel point to a view point.
    public func imageToView(_ imagePoint: CGPoint) -> CGPoint {
        let origin = imageOriginInView
        return CGPoint(
            x: origin.x + imagePoint.x * zoom,
            y: origin.y + imagePoint.y * zoom
        )
    }

    /// Converts a view point to an image pixel point.
    public func viewToImage(_ viewPoint: CGPoint) -> CGPoint {
        let origin = imageOriginInView
        guard zoom > 1e-6 else { return .zero }
        return CGPoint(
            x: (viewPoint.x - origin.x) / zoom,
            y: (viewPoint.y - origin.y) / zoom
        )
    }

    /// Computes a zoom level that comfortably fits `imageSize` inside `canvasSize`.
    public static func fitZoom(
        imageSize: CGSize,
        canvasSize: CGSize,
        padding: CGFloat = 56
    ) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1.0 }
        let availW = max(canvasSize.width - padding * 2, 64)
        let availH = max(canvasSize.height - padding * 2, 64)
        let z = min(availW / imageSize.width, availH / imageSize.height)
        return max(minZoom, min(maxZoom, z))
    }

    /// Returns a new transform zoomed to `targetZoom` while keeping the image pixel under
    /// `anchorInView` fixed at the same view position.
    public func zoomed(to targetZoom: CGFloat, around anchorInView: CGPoint) -> ViewportTransform {
        let clampedZoom = max(Self.minZoom, min(Self.maxZoom, targetZoom))
        let imagePoint = viewToImage(anchorInView)
        // Solve for new panOffset so imagePoint maps back to anchorInView:
        // anchor.x = (canvasW - imageW * clampedZoom)/2 + newPan.x + imagePoint.x * clampedZoom
        let newScaledW = imageSize.width * clampedZoom
        let newScaledH = imageSize.height * clampedZoom
        let newPanX = anchorInView.x - (canvasSize.width - newScaledW) * 0.5 - imagePoint.x * clampedZoom
        let newPanY = anchorInView.y - (canvasSize.height - newScaledH) * 0.5 - imagePoint.y * clampedZoom
        return ViewportTransform(
            imageSize: imageSize,
            canvasSize: canvasSize,
            zoom: clampedZoom,
            panOffset: CGSize(width: newPanX, height: newPanY)
        )
    }
}
