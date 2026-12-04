import AppKit
import SwiftUI

@main
struct PictureAndFaxViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = ViewerViewModel()

    var body: some Scene {
        WindowGroup {
            MainViewerView(viewModel: viewModel)
                .preferredColorScheme(.dark)
                .onAppear {
                    appDelegate.onOpenURLs = { urls in
                        if let first = urls.first {
                            viewModel.openURL(first)
                        }
                    }
                    // Handle shimgvw.dll-compatible CLI flags & file arguments
                    let launch = LaunchCommand.parse(Array(CommandLine.arguments.dropFirst()))
                    switch launch {
                    case .open(let url, let startSlideshow):
                        if FileManager.default.fileExists(atPath: url.path) {
                            viewModel.openURL(url)
                            if startSlideshow {
                                viewModel.startSlideshow()
                            }
                        }
                    case .printTo(let url, let printerName):
                        if FileManager.default.fileExists(atPath: url.path) {
                            viewModel.openURL(url)
                            if let img = viewModel.currentImage {
                                ImageEngine.printImage(img, title: url.lastPathComponent, printerName: printerName)
                            }
                        }
                    case .none:
                        if let pending = appDelegate.pendingURLs.first {
                            viewModel.openURL(pending)
                            appDelegate.pendingURLs.removeAll()
                        }
                    }
                }
        }
        .defaultSize(width: 980, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Picture or Folder...") {
                    viewModel.openFilePanel()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(after: .newItem) {
                Button("Copy To...") {
                    viewModel.copyToFolder()
                }
                .disabled(viewModel.currentURL == nil)

                Button("Open for Editing") {
                    viewModel.openForEditing()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.currentURL == nil)

                Divider()

                Button("Print...") {
                    viewModel.printCurrentPicture()
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(viewModel.currentImage == nil)

                Divider()

                Button("Move to Trash") {
                    viewModel.deleteCurrentPicture()
                }
                .disabled(viewModel.currentURL == nil)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Copy Image") {
                    viewModel.copyImageToClipboard()
                }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(viewModel.currentImage == nil)
            }

            CommandMenu("Image") {
                Button("Next Picture") {
                    viewModel.nextPicture()
                }
                .disabled(!viewModel.hasImages)

                Button("Previous Picture") {
                    viewModel.previousPicture()
                }
                .disabled(!viewModel.hasImages)

                if viewModel.isMultiPageDocument {
                    Divider()
                    Button("Next Page") {
                        viewModel.nextPage()
                    }
                    .disabled(viewModel.currentPage + 1 >= viewModel.pageCount)

                    Button("Previous Page") {
                        viewModel.previousPage()
                    }
                    .disabled(viewModel.currentPage <= 0)
                }

                Divider()

                Button("Rotate Clockwise") {
                    viewModel.rotateClockwise()
                }
                .keyboardShortcut("k", modifiers: .command)
                .disabled(viewModel.currentImage == nil)

                Button("Rotate Counterclockwise") {
                    viewModel.rotateCounterclockwise()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(viewModel.currentImage == nil)

                Divider()

                Button("Set as Desktop Background") {
                    viewModel.setAsDesktopBackground()
                }
                .disabled(viewModel.currentURL == nil)

                Button("Properties") {
                    viewModel.showPropertiesSheet = true
                }
                .keyboardShortcut("i", modifiers: .command)
                .disabled(viewModel.metadata == nil)
            }

            CommandMenu("View") {
                Button("Best Fit") {
                    viewModel.setBestFit()
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(viewModel.currentImage == nil)

                Button("Actual Size (100%)") {
                    viewModel.setActualSize()
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(viewModel.currentImage == nil)

                Divider()

                Button(viewModel.isSlideshowActive ? "Stop Slideshow" : "Start Slideshow") {
                    viewModel.toggleSlideshow()
                }
                .disabled(!viewModel.hasImages)

                Divider()

                Toggle("Folder Thumbnails (Filmstrip)", isOn: $viewModel.showFilmstrip)
                    .keyboardShortcut("t", modifiers: .command)
                Toggle("Annotations Toolbar", isOn: $viewModel.showAnnotationToolbar)
                Toggle("Classic XP Theme", isOn: $viewModel.classicXPTheme)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?
    var pendingURLs: [URL] = []

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let onOpenURLs {
            onOpenURLs(urls)
        } else {
            pendingURLs.append(contentsOf: urls)
        }
    }
}
