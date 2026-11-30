#if os(macOS)
import AppKit
import UniformTypeIdentifiers
import MyBetterLifeCore

/// Reads image content from an `NSPasteboard` for pasting into notes.
///
/// Handles the three common sources:
/// - Screenshot to clipboard (⌘⌃⇧4): only `public.png` / `public.tiff`.
/// - Image file copied in Finder (⌘C): `public.file-url` + a Finder *icon* TIFF. Uses the file's
///   real bytes, never the icon.
/// - "Copiar imagem" in a browser: `public.tiff`/`public.png` plus `public.html`/`public.url`. Uses
///   the image data.
///
/// Rich text that also carries a picture of itself (Word, Pages, Numbers, Excel) stays text, so
/// normal text paste is unchanged.
enum NoteClipboardImage {
    private enum Source {
        case file(URL)
        case data(NSPasteboard.PasteboardType)
    }

    /// Cheap check for menu validation: never decodes the image.
    static func containsImage(in pasteboard: NSPasteboard) -> Bool {
        source(in: pasteboard) != nil
    }

    /// Image bytes ready to store: the original PNG/JPEG when possible, otherwise converted to PNG.
    static func imageData(from pasteboard: NSPasteboard) -> Data? {
        switch source(in: pasteboard) {
        case .file(let url)?:
            guard let raw = try? Data(contentsOf: url), !raw.isEmpty, NSImage(data: raw) != nil else {
                return nil
            }
            let ext = url.pathExtension.lowercased()
            if ext == "png" || ext == "jpg" || ext == "jpeg" {
                return raw
            }
            return pngData(from: raw)
        case .data(let type)?:
            guard let raw = pasteboard.data(forType: type), !raw.isEmpty else { return nil }
            if type == .png, NSBitmapImageRep(data: raw) != nil {
                return raw
            }
            return pngData(from: raw)
        case nil:
            return nil
        }
    }

    private static func source(in pasteboard: NSPasteboard) -> Source? {
        // 1. Finder files: the real file wins. Any other file (pdf, txt…) means "no image",
        //    so the Finder icon TIFF that rides along is never pasted.
        let fileURLs = (pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]) ?? []
        if !fileURLs.isEmpty {
            let imageFile = fileURLs.first { url in
                isImageFile(url) && FileManager.default.fileExists(atPath: url.path)
            }
            return imageFile.map { .file($0) }
        }

        guard let types = pasteboard.types, !types.isEmpty else { return nil }

        // 2. Rich text with real words keeps pasting as text, even when the source app adds
        //    a picture of it (Word, Pages, Numbers, Excel).
        if types.contains(.rtf) || types.contains(.rtfd),
           let text = pasteboard.string(forType: .string),
           isMeaningfulText(text) {
            return nil
        }

        // 3. Direct image data (screenshots, browsers, Preview, Slack…). PNG first.
        if types.contains(.png) {
            return .data(.png)
        }
        for type in types where type == .tiff || UTType(type.rawValue)?.conforms(to: .image) == true {
            return .data(type)
        }
        return nil
    }

    private static func isImageFile(_ url: URL) -> Bool {
        if RichNoteDocument.isSupportedImageFileURL(url) { return true }
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    /// True when the text is more than just a URL (browsers put the image URL next to the image).
    private static func isMeaningfulText(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if !trimmed.contains(where: { $0.isWhitespace }),
           let scheme = URL(string: trimmed)?.scheme?.lowercased(),
           ["http", "https", "file", "data", "blob"].contains(scheme) {
            return false
        }
        return true
    }

    private static func pngData(from data: Data) -> Data? {
        if let rep = NSBitmapImageRep(data: data),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        if let image = NSImage(data: data),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return png
        }
        return nil
    }
}

/// `NSTextView` whose ⌘V pastes clipboard images through `onPasteImage`.
///
/// Root cause of the ⌘V beep: with `importsGraphics = false`, `readablePasteboardTypes` has no
/// image types, so `NSTextView.validateMenuItem(_:)` disables Edit > Paste when the clipboard
/// holds only PNG/TIFF (a screenshot). AppKit then beeps and never calls `paste(_:)`. We enable
/// `paste:` ourselves when the clipboard has an image, and also handle ⌘V as a key equivalent so
/// it works even when the menu is unavailable.
class ImagePasteTextView: NSTextView {
    var onPasteImage: ((Data) -> Void)?
    /// Pasteboard used for image paste. Tests inject a private one; the app uses the general one.
    var imagePasteboard: NSPasteboard = .general

    var canPasteImage: Bool {
        isEditable && onPasteImage != nil && NoteClipboardImage.containsImage(in: imagePasteboard)
    }

    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)), canPasteImage {
            return true
        }
        return super.validateMenuItem(menuItem)
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), canPasteImage {
            return true
        }
        return super.validateUserInterfaceItem(item)
    }

    override func paste(_ sender: Any?) {
        if isEditable, let onPasteImage, let imageData = NoteClipboardImage.imageData(from: imagePasteboard) {
            onPasteImage(imageData)
            return
        }
        // Plain text keeps the Markdown clean.
        pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self,
           event.modifierFlags.intersection([.command, .control, .shift, .option]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "v",
           canPasteImage {
            paste(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
#endif
