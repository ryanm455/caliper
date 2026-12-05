import CoreGraphics
import Foundation

/// Kind of image feature detected by the magnetic edge/corner snapper.
public enum MagneticFeatureKind: String, Equatable, Sendable {
    case corner
    case edge
}

/// Result of a magnetic feature snap in image pixel coordinates.
public struct MagneticSnapResult: Equatable, Sendable {
    public var point: CGPoint
    public var kind: MagneticFeatureKind
    public var strength: Double

    public init(point: CGPoint, kind: MagneticFeatureKind, strength: Double) {
        self.point = point
        self.kind = kind
        self.strength = strength
    }
}

/// Fast local Harris-corner + Sobel-edge magnetic snapper operating on a small cropped patch
/// around the cursor (< 0.5 ms per frame on Apple Silicon, independent of full image size).
public enum ImageEdgeSnapper {

    /// Finds the strongest nearby corner (preferred) or sharp edge within `searchRadius` image pixels.
    public static func snap(
        near imagePoint: CGPoint,
        in cgImage: CGImage,
        searchRadius: Int = 14
    ) -> MagneticSnapResult? {
        let imgW = cgImage.width
        let imgH = cgImage.height
        guard imgW >= 9, imgH >= 9 else { return nil }

        let r = max(4, min(24, searchRadius))
        let pad = 3 // Margin for 3x3 Sobel + 3x3 Harris structure tensor
        let cx = Int(imagePoint.x.rounded())
        let cy = Int(imagePoint.y.rounded())

        let x0 = max(0, cx - r - pad)
        let y0 = max(0, cy - r - pad)
        let x1 = min(imgW, cx + r + pad + 1)
        let y1 = min(imgH, cy + r + pad + 1)
        let w = x1 - x0
        let h = y1 - y0
        guard w >= 7, h >= 7 else { return nil }

        let cropRect = CGRect(x: x0, y: y0, width: w, height: h)
        guard let patch = cgImage.cropping(to: cropRect) else { return nil }

        // Render patch into compact 8-bit grayscale buffer
        var gray = [UInt8](repeating: 0, count: w * h)
        let graySpace = CGColorSpaceCreateDeviceGray()
        let rendered = gray.withUnsafeMutableBytes { rawBuf -> Bool in
            guard let ptr = rawBuf.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w,
                      space: graySpace,
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            // CGContext bitmap memory is top-down: drawing unflipped maps top row of `patch` (y0) to row 0 of `gray`.
            ctx.draw(patch, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard rendered else { return nil }

        // 1. Compute Sobel gradients Gx, Gy normalized to [0, 1]
        var gx = [Double](repeating: 0, count: w * h)
        var gy = [Double](repeating: 0, count: w * h)
        var mag = [Double](repeating: 0, count: w * h)

        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let idx = y * w + x
                let tl = Double(gray[(y - 1) * w + (x - 1)])
                let tc = Double(gray[(y - 1) * w + x])
                let tr = Double(gray[(y - 1) * w + (x + 1)])
                let ml = Double(gray[y * w + (x - 1)])
                let mr = Double(gray[y * w + (x + 1)])
                let bl = Double(gray[(y + 1) * w + (x - 1)])
                let bc = Double(gray[(y + 1) * w + x])
                let br = Double(gray[(y + 1) * w + (x + 1)])

                let dx = (-tl + tr - 2 * ml + 2 * mr - bl + br) / 1020.0
                let dy = (-tl - 2 * tc - tr + bl + 2 * bc + br) / 1020.0
                gx[idx] = dx
                gy[idx] = dy
                mag[idx] = hypot(dx, dy)
            }
        }

        // 2. Compute Harris corner response inside the valid search circle
        let relCX = Double(imagePoint.x) - Double(x0)
        let relCY = Double(imagePoint.y) - Double(y0)
        let maxDistSq = Double(r * r)

        var harris = [Double](repeating: 0, count: w * h)
        var bestCornerScore: Double = 0
        var bestCornerX = -1
        var bestCornerY = -1

        var bestEdgeScore: Double = 0
        var bestEdgeX = -1
        var bestEdgeY = -1

        let harrisK = 0.05

        for y in 2..<(h - 2) {
            for x in 2..<(w - 2) {
                let ddx = Double(x) - relCX
                let ddy = Double(y) - relCY
                let distSq = ddx * ddx + ddy * ddy
                guard distSq <= maxDistSq else { continue }

                // Gentle Gaussian distance preference so closer features win ties
                let proximityWeight = exp(-distSq / (2.0 * Double(r * r) * 0.45))

                var sxx: Double = 0
                var syy: Double = 0
                var sxy: Double = 0
                for wy in -1...1 {
                    for wx in -1...1 {
                        let kIdx = (y + wy) * w + (x + wx)
                        let ix = gx[kIdx]
                        let iy = gy[kIdx]
                        sxx += ix * ix
                        syy += iy * iy
                        sxy += ix * iy
                    }
                }
                let det = sxx * syy - sxy * sxy
                let trace = sxx + syy
                let response = det - harrisK * trace * trace
                let idx = y * w + x
                harris[idx] = max(0, response)

                let cornerScore = response * proximityWeight
                if response > 0.0018 && cornerScore > bestCornerScore {
                    bestCornerScore = cornerScore
                    bestCornerX = x
                    bestCornerY = y
                }

                let m = mag[idx]
                let edgeScore = m * proximityWeight
                if m > 0.14 && edgeScore > bestEdgeScore {
                    bestEdgeScore = edgeScore
                    bestEdgeX = x
                    bestEdgeY = y
                }
            }
        }

        // 3. Prefer a detected sharp corner, with 3x3 weighted sub-pixel refinement
        if bestCornerX >= 0 {
            let refined = refineSubpixel(
                centerX: bestCornerX,
                centerY: bestCornerY,
                width: w,
                height: h,
                field: harris
            )
            return MagneticSnapResult(
                point: CGPoint(x: Double(x0) + refined.x, y: Double(y0) + refined.y),
                kind: .corner,
                strength: bestCornerScore
            )
        }

        // 4. Otherwise snap to strongest nearby edge pixel with sub-pixel refinement
        if bestEdgeX >= 0 {
            let refined = refineSubpixel(
                centerX: bestEdgeX,
                centerY: bestEdgeY,
                width: w,
                height: h,
                field: mag
            )
            return MagneticSnapResult(
                point: CGPoint(x: Double(x0) + refined.x, y: Double(y0) + refined.y),
                kind: .edge,
                strength: bestEdgeScore
            )
        }

        return nil
    }

    /// Refines a peak location `(centerX, centerY)` to sub-pixel precision using a local 3x3 centroid.
    private static func refineSubpixel(
        centerX: Int,
        centerY: Int,
        width: Int,
        height: Int,
        field: [Double]
    ) -> CGPoint {
        var sumW: Double = 0
        var sumX: Double = 0
        var sumY: Double = 0
        let peak = field[centerY * width + centerX]
        let floorThreshold = peak * 0.45

        for dy in -1...1 {
            for dx in -1...1 {
                let nx = centerX + dx
                let ny = centerY + dy
                guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                let v = max(0, field[ny * width + nx] - floorThreshold)
                sumW += v
                sumX += Double(nx) * v
                sumY += Double(ny) * v
            }
        }
        guard sumW > 1e-12 else {
            return CGPoint(x: Double(centerX) + 0.5, y: Double(centerY) + 0.5)
        }
        return CGPoint(x: sumX / sumW + 0.5, y: sumY / sumW + 0.5)
    }
}
