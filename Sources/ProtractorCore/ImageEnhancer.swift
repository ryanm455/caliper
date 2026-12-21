import CoreGraphics
import CoreImage
import Foundation

/// Non-destructive image visibility adjustments to make low-contrast edges easier to measure.
public struct ImageAdjustments: Equatable, Codable, Sendable {
    /// Brightness delta in [-0.6, +0.6], 0 = neutral.
    public var brightness: Double = 0.0
    /// Contrast multiplier in [0.5, 2.5], 1.0 = neutral.
    public var contrast: Double = 1.0
    /// Inverts colors (great for turning bright scans into dark blueprint view or vice versa).
    public var invertColors: Bool = false
    /// Blends a crisp Sobel edge-detection pass over the image to reveal faint contours.
    public var highlightEdges: Bool = false

    public var isIdentity: Bool {
        abs(brightness) < 1e-4 && abs(contrast - 1.0) < 1e-4 && !invertColors && !highlightEdges
    }

    public init(
        brightness: Double = 0.0,
        contrast: Double = 1.0,
        invertColors: Bool = false,
        highlightEdges: Bool = false
    ) {
        self.brightness = brightness
        self.contrast = contrast
        self.invertColors = invertColors
        self.highlightEdges = highlightEdges
    }

    public static let neutral = ImageAdjustments()
}

/// CoreImage-backed non-destructive display enhancement renderer.
@MainActor
public enum ImageEnhancer {
    private static let sharedContext = CIContext(options: [.useSoftwareRenderer: false])

    public static func apply(
        _ adjustments: ImageAdjustments,
        to source: CGImage
    ) -> CGImage {
        guard !adjustments.isIdentity else { return source }

        var output = CIImage(cgImage: source)
        let extent = output.extent

        // 1. Brightness & Contrast
        if abs(adjustments.brightness) > 1e-4 || abs(adjustments.contrast - 1.0) > 1e-4 {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(output, forKey: kCIInputImageKey)
                filter.setValue(adjustments.brightness, forKey: kCIInputBrightnessKey)
                filter.setValue(adjustments.contrast, forKey: kCIInputContrastKey)
                filter.setValue(1.0, forKey: kCIInputSaturationKey)
                if let filtered = filter.outputImage {
                    output = filtered
                }
            }
        }

        // 2. Invert Colors
        if adjustments.invertColors {
            if let inv = CIFilter(name: "CIColorInvert") {
                inv.setValue(output, forKey: kCIInputImageKey)
                if let inverted = inv.outputImage {
                    output = inverted
                }
            }
        }

        // 3. Edge Highlight contour overlay (CIEdges blended additively onto dimmed base)
        if adjustments.highlightEdges {
            if let edges = CIFilter(name: "CIEdges") {
                edges.setValue(output, forKey: kCIInputImageKey)
                edges.setValue(3.0, forKey: kCIInputIntensityKey)
                if let edgeImg = edges.outputImage {
                    if let blend = CIFilter(name: "CIScreenBlendMode") {
                        blend.setValue(edgeImg, forKey: kCIInputImageKey)
                        blend.setValue(output, forKey: kCIInputBackgroundImageKey)
                        if let blended = blend.outputImage {
                            output = blended
                        }
                    } else {
                        output = edgeImg
                    }
                }
            }
        }

        return sharedContext.createCGImage(output, from: extent) ?? source
    }
}
