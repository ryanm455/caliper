# Caliper for macOS

A native macOS precision measurement & drafting studio for measuring **angles**, **distances**, and **areas** directly on images, screenshots, and PDF blueprints.

Built with **Swift 6**, **SwiftUI**, **AppKit**, **CoreGraphics**, **CoreImage**, **ImageIO**, and **PDFKit** — zero external dependencies.

## Features

- **Angles (Protractor Tool — `⌘N` / `⇧⌘P`)**:
  - Defaults to a clean CAD **Minimal Arc** with rays, shaded wedge, hollow crosshair reticle, and automatic architectural **90° square right-angle indicator**.
  - Optional opt-in **180° Drafting Protractor** and **360° Compass** dial overlays with configurable radius, opacity, and `0°` baseline modes (`Align to Ray A`, `Horizontal Level`, `Free Rotation`).
  - Full readouts: Interior (`0°–180°`), Reflex (`360° − θ`), Supplementary, Complementary, Radians, Degrees–Minutes–Seconds (DMS), Slope `%` & Roof Pitch (`rise:12`), and per-ray horizontal headings.
- **Distances (Ruler Tool — `⌘R` / `⇧⌘L`)**:
  - Defaults to a clean **CAD Dimension Line** with perpendicular witness caps and arrowheads; optional **Drafting Straightedge** graduated scale overlay on the active ruler (`px`, `mm`, `cm`, `m`, `in`, `ft`, `pt`).
  - **One-Click Real-World Scale Calibration**: align a ruler to any known reference (like a scale bar or doorway), enter its real-world length and unit, and every ruler & polygon area converts automatically.
  - Optional dashed **ΔX / ΔY** horizontal & vertical component breakdown.
- **Areas & Paths (Polygon Tool — `⌘K`)**:
  - Click vertices around any shape; click vertex 1, double-click, or press `Enter` to close (or choose **Open Path** for multi-segment polylines).
  - Exact **Shoelace Area** (`px²`, `mm²`, `cm²`, `m²`, `in²`, `ft²`), perimeter, vertex count, draggable vertices, and per-edge length tags.
- **Magnetic Corner & Edge Snap (`M` or hold `⌥`)**:
  - Real-time local **Harris Corner + Sobel Edge** sub-pixel snapping locks vertices and endpoints onto sharp corners (`◇`) and edges (`○`) in photos, blueprints, and CAD drawings.
- **Precision Optical Loupe & Non-Destructive Image Visibility**:
  - `5×` **Pixel Magnifier Loupe** with `1 px` optical grid, live measurement reading header, magnetic lock indicator, and sub-pixel coordinates.
  - Non-destructive **CoreImage Adjustments**: Brightness, Contrast, Invert Colors (blueprint/negative), and Sobel Edge Highlighting.
- **Native macOS Workflow & Export**:
  - **Capture Screen Region** (`⌥⌘4` or dock camera button) to measure anything currently on your Mac display.
  - Drag & drop images (PNG, JPEG, HEIC, TIFF, WebP), PDFs (rendered at high DPI), or saved `.caliper` workspace files; paste screenshots (`⌘V`); or load the built-in **Calibration Blueprint Sample** (`⇧⌘B`).
  - **Save & Reopen `.caliper` Workspaces** (`⌘S`), **Export Annotated PNG/JPEG** (`⇧⌘E`), **Export CSV Report** (`⇧⌘T`), and **Copy Markdown Summary Table** (`⌥⌘T`).

## Build & Run

```bash
# Run unit tests (Xcode)
swift test

# Run unit tests (Command Line Tools without full Xcode)
swift test -Xswiftc -load-plugin-library -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib

# Run directly from SwiftPM
swift run Caliper

# Package standalone macOS .app bundle (build/Caliper.app)
./scripts/bundle_app.sh
open build/Caliper.app
```

You can also open any image or `.caliper` workspace directly:

```bash
open -a build/Caliper.app /path/to/photo.png
```
