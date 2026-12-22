# Caliper for macOS

Measure angles, distances and areas on images, screenshots and PDF plans. Start in pixels, then use one known length to convert the whole drawing to real-world units.

**[Download Caliper for Mac](https://github.com/ryanm455/caliper/releases/latest/download/Caliper-macOS.zip)** · [Release notes and checksum](https://github.com/ryanm455/caliper/releases/latest)

Requires macOS 14 or later on Apple silicon or Intel. Unzip the download and drag **Caliper.app** into Applications. You don’t need Xcode or Swift to use the app.

The app is ad-hoc signed and hasn’t been notarized by Apple. macOS may block the first launch. If you trust the download, follow [Apple’s instructions for opening an app from an unidentified developer](https://support.apple.com/guide/mac-help/mh40616/mac).

![The six corners of the sample hexagon traced in Caliper, with calibrated area and perimeter readings](docs/screenshots/area.png)

[Run from source](#run-from-source) · [Try the sample](#measure-the-sample-blueprint) · [Shortcuts](#shortcuts) · [Export](#save-and-export) · [Build and test](#build-and-test)

Choose **Try Sample Blueprint** to follow the walkthrough below. For your own project, drop a file onto the window, paste an image with **⌘V**, or capture a screen region with **⌥⌘4**.

![Caliper welcome window with Open File, Capture Region, Paste Image and Try Sample Blueprint](docs/screenshots/welcome.png)

Caliper opens PNG, JPEG, HEIC, TIFF, WebP and saved `.caliper` workspaces. For PDFs it renders **only the first page**, up to 8,192 pixels on the longest side. If you need another page, export that page separately first.

## Measure the sample blueprint

### 1. Check the roof pitch

Press **⇧⌘B** to load the sample. Select **Roof Pitch** in the inspector. The left edge of the roof makes a **30°** angle with the horizontal beam.

Choose the middle toolbar style to see the 180° protractor shown below. To measure another angle, press **⌘N**. Click the vertex first, then one point on each ray. Drag any handle to refine the reading.

![Caliper showing a 30° roof pitch on the sample blueprint, with the angle inspector open](docs/screenshots/angle.png)

### 2. Set the scale

The sample scale bar shows that **100 px represents 1 m**. The orange **Ramp Run** ruler spans 560 px, so its real length is **5.6 m**.

1. Select **Ramp Run** on the canvas or in the inspector.
2. Under **Calibrate Scale from This Ruler**, enter `5.6`, choose `m` and click **Set**.
3. For the graduated scale shown below, choose **Drafting Straightedge** in the toolbar.
4. To check the calibration, press **⌘R** and click both ends of the scale bar. The new ruler should read about **5 m**.

![The Ramp Run ruler calibrated to 5.6 metres, with the reference length and unit in the inspector](docs/screenshots/scale.png)

On your own drawing, place a ruler along a dimension you know. Use a long reference for better accuracy. Caliper applies one scale to the entire image, so perspective in a photograph can distort measurements at different depths.

### 3. Trace an area or path

Press **⌘K** and click the six outer corners of the hexagon in the lower right. Press **Return** to close it. Expect a perimeter of about **9 m** and an area of **5.85 m²**, as shown at the top of this page. To see two decimal places, choose **Settings → Ruler Instrument → Precision → 0.00**.

For a route, click **Open Path** after placing at least two points. Caliper adds the segment lengths without joining the last point to the first.

## Shortcuts

Use the single-key shortcuts with the canvas focused. Pinch or use the scroll wheel to zoom. Drag with two fingers on a trackpad to pan.

| Action | Shortcut |
| --- | --- |
| Open a file or workspace | ⌘O |
| Place an angle, ruler or polygon | ⌘N / ⌘R / ⌘K |
| Add a ready-to-adjust protractor or ruler | ⇧⌘P / ⇧⌘L |
| Toggle magnetic snapping to corners and edges | M |
| Snap temporarily | Hold ⌥ |
| Constrain an angle | Hold ⇧ |
| Remove the last point while drawing | Delete |
| Cancel placement | Esc |
| Pan while drawing | Hold Space and drag |
| Fit the image / show at 100% | ⌘0 / ⌘1 |
| Toggle the magnifier / inspector | ⌥⌘L / ⌥⌘I |
| Undo / redo | ⌘Z / ⇧⌘Z |

For faint scans, open **Settings** in the inspector to adjust brightness and contrast, invert colours or highlight edges. These adjustments leave the source file untouched.

## Save and export

| Goal | Action | Shortcut |
| --- | --- | --- |
| Keep editing later | Save a `.caliper` workspace | ⌘S |
| Share a marked-up image | Export PNG or JPEG | ⇧⌘E |
| Paste the annotated image | Copy annotated image | ⌥⌘C |
| Use the readings in a spreadsheet | Export CSV | ⇧⌘T |
| Add a table to a GitHub issue | Copy Markdown table | ⌥⌘T |
| Paste a single value | Copy selected reading | ⌘C |

A workspace embeds the image, measurements, scale and display settings. Anyone who receives the file can access the image.

## Run from source

Install Xcode 16 or newer, or the Xcode Command Line Tools with Swift 6. Then run these commands in Terminal.

```sh
git clone https://github.com/ryanm455/caliper.git
cd caliper
swift run Caliper
```

## Build and test

Run from the repository root with Xcode selected.

```sh
swift test
./scripts/bundle_app.sh
open build/Caliper.app
```

If you only have the Command Line Tools and Swift cannot load the Testing macros, run the tests with the bundled plugin.

```sh
swift test -Xswiftc -load-plugin-library \
  -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
```

## Publishing a release

Push a new version tag in the form `vMAJOR.MINOR.PATCH` from the commit you want to release. The [macOS workflow](.github/workflows/macos.yml) runs the tests, builds both architectures, checks the extracted app and publishes the ZIP and its SHA-256 checksum to GitHub Releases.
