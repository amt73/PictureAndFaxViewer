# Picture & Fax Viewer for macOS

A native macOS (SwiftUI + AppKit) recreation of the classic **Windows Picture and Fax Viewer** (`shimgvw.dll`) and **Photo Printing Wizard** (`photowiz.dll`), featuring a modern dark interface.

## Features

- **Folder & Multi-Page Navigation:** Naturally sorted folder browsing (`Left`/`Right`, `Space`, `Page Up`/`Page Down`) plus multi-page TIFF & Fax (`.tif`, `.tiff`, `.fax`) page navigation and animated GIF playback.
- **Zoom & Pan:** Best Fit (`/`), Actual Size 100% (`*`), Zoom In/Out (`+`/`-`), pinch-to-zoom, drag-to-pan, and double-click toggle.
- **Lossless & Multi-Page Rotation:** 90° clockwise (`Cmd+K`) and counterclockwise (`Cmd+L`) rotation on disk (lossless EXIF orientation update for JPEGs; page-preserving pixel rotation for PNG/TIFF/multi-page TIFF; read-only file protection).
- **Annotations Toolbar:** Per-page markup overlays (Freehand, Highlighter, Straight Line, Hollow Box, Redaction, Text, Sticky Note) with sidecar persistence and annotated export.
- **Photo Printing Wizard (`photowiz.dll` parity):** Layout templates (Full Page, 13×18 cm 2-up, 10×15 cm 4-up, 9×13 cm 9-up, Wallet 12-up, Contact Sheet 35-up), multi-image folder printing, copies, orientation, crop-to-fill, and live multi-page preview.
- **Slideshow & System Actions:** Full-window slideshow (`F11` / `Space` pause / `Esc` exit), Set as Desktop Background, Copy Image, Copy To..., Open for Editing (`Cmd+E`), Move to Trash (`Delete`), and Properties / EXIF / Compression / Color Profile inspector (`Cmd+I`).
- **CLI Parity (`shimgvw.dll` exports):**
  - `--fullscreen <path>` / `ImageView_FullscreenW <path>`
  - `--slideshow <path>`
  - `--print-to <path> ["Printer Name"]` / `ImageView_PrintToW <path> ["Printer Name"]`

## Requirements

- macOS 14.0+
- Xcode 15+ / Swift 5.10+

## Getting Started

### Open in Xcode
```bash
open Package.swift
```

### Run Tests
```bash
swift test
```

### Build `.app` Bundle & `.dmg` Installer
```bash
./build_app.sh
```
Outputs:
- `build/Picture & Fax Viewer.app`
- `build/PictureAndFaxViewer.dmg`

To sign with an Apple Developer ID certificate:
```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build_app.sh
```

## Contributing

1. Fork the repository or create a feature branch from `main`:
   ```bash
   git checkout -b feature/my-improvement
   ```
2. Make your changes and verify all tests pass (`swift test`).
3. Open a Pull Request describing your changes.
