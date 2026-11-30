#if os(macOS)
import AppKit
import Foundation
import Testing
@testable import MyBetterLifeUI

/// ⌘V image paste in notes, driven by private (named) pasteboards so the user's clipboard is untouched.
@Suite("Clipboard Image Paste (⌘V)")
@MainActor
struct ClipboardImagePasteTests {

    // MARK: - Helpers

    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]

    private func makePasteboard() -> NSPasteboard {
        let pb = NSPasteboard(name: NSPasteboard.Name("mbl-test-\(UUID().uuidString)"))
        pb.clearContents()
        return pb
    }

    private func solidImage(_ color: NSColor, size: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        color.set()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        image.unlockFocus()
        return image
    }

    private func pngData(_ color: NSColor, size: Int = 4) -> Data {
        let tiff = solidImage(color, size: size).tiffRepresentation!
        return NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
    }

    private func tiffData(_ color: NSColor, size: Int = 4) -> Data {
        solidImage(color, size: size).tiffRepresentation!
    }

    private func pixelSize(_ data: Data) -> Int? {
        NSBitmapImageRep(data: data)?.pixelsWide
    }

    private func isPNG(_ data: Data?) -> Bool {
        guard let data, data.count >= 4 else { return false }
        return Array(data.prefix(4)) == Self.pngSignature
    }

    private func write(_ item: NSPasteboardItem, to pb: NSPasteboard) {
        pb.clearContents()
        #expect(pb.writeObjects([item]))
    }

    private func tempFile(named name: String, contents: Data) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mbl-paste-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try contents.write(to: url)
        return url
    }

    private func makeEditor(pasteboard: NSPasteboard, onPaste: @escaping (Data) -> Void) -> ImagePasteTextView {
        let textView = ImagePasteTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        // Same configuration as the note editor (LiveMarkdownMacTextView).
        textView.isEditable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.imagePasteboard = pasteboard
        textView.onPasteImage = onPaste
        return textView
    }

    // MARK: - (a) Screenshot to clipboard: PNG/TIFF only

    @Test("Root cause: an editor with importsGraphics=false has no readable type for a PNG-only clipboard")
    func rootCauseReadableTypesLackImages() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        pb.setData(pngData(.red), forType: .png)

        let plain = NSTextView()
        plain.isEditable = true
        plain.isRichText = true
        plain.importsGraphics = false
        // This is why AppKit disabled Edit > Paste and ⌘V beeped before the fix.
        #expect(pb.availableType(from: plain.readablePasteboardTypes) == nil)
    }

    @Test("Screenshot with PNG only: detected and pasted as the original PNG bytes")
    func screenshotPNGOnly() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let png = pngData(.red)
        pb.setData(png, forType: .png)

        #expect(NoteClipboardImage.containsImage(in: pb))
        #expect(NoteClipboardImage.imageData(from: pb) == png)
    }

    @Test("Screenshot with TIFF only: detected and converted to PNG")
    func screenshotTIFFOnly() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let tiff = tiffData(.blue, size: 6)
        pb.setData(tiff, forType: .tiff)

        #expect(NoteClipboardImage.containsImage(in: pb))
        let data = NoteClipboardImage.imageData(from: pb)
        #expect(isPNG(data))
        #expect(data.flatMap(pixelSize) == pixelSize(tiff))
    }

    // MARK: - (b) Finder: file URL + icon TIFF

    @Test("Finder-copied PNG file: uses the file's real bytes, not the Finder icon TIFF")
    func finderImageFilePrefersRealFile() throws {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let realPNG = pngData(.green, size: 10)
        let url = try tempFile(named: "foto.png", contents: realPNG)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(tiffData(.gray, size: 32), forType: .tiff) // Finder icon
        item.setString("foto.png", forType: .string)
        write(item, to: pb)

        #expect(NoteClipboardImage.containsImage(in: pb))
        #expect(NoteClipboardImage.imageData(from: pb) == realPNG)
    }

    @Test("Finder-copied TIFF file: converted to PNG from the file, not the icon")
    func finderTIFFFileConvertedToPNG() throws {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let fileTIFF = tiffData(.orange, size: 12)
        let url = try tempFile(named: "scan.tiff", contents: fileTIFF)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(tiffData(.gray, size: 32), forType: .tiff)
        write(item, to: pb)

        let data = NoteClipboardImage.imageData(from: pb)
        #expect(isPNG(data))
        #expect(data.flatMap(pixelSize) == pixelSize(fileTIFF))
    }

    @Test("Finder-copied non-image file: never pastes the Finder icon")
    func finderNonImageFileIgnoresIcon() throws {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let url = try tempFile(named: "notas.txt", contents: Data("olá".utf8))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(tiffData(.gray, size: 32), forType: .tiff)
        item.setString("notas.txt", forType: .string)
        write(item, to: pb)

        #expect(!NoteClipboardImage.containsImage(in: pb))
        #expect(NoteClipboardImage.imageData(from: pb) == nil)
    }

    // MARK: - (c) Browser "Copiar imagem": image + HTML/URL

    @Test("Browser copy (TIFF + HTML + URL + URL text): pastes the image")
    func browserTIFFWithHTMLAndURL() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let tiff = tiffData(.purple, size: 8)
        let item = NSPasteboardItem()
        item.setData(tiff, forType: .tiff)
        item.setString("<img src=\"https://example.com/foto.jpg\">", forType: .html)
        item.setString("https://example.com/foto.jpg", forType: .URL)
        item.setString("https://example.com/foto.jpg", forType: .string)
        write(item, to: pb)

        #expect(NoteClipboardImage.containsImage(in: pb))
        let data = NoteClipboardImage.imageData(from: pb)
        #expect(isPNG(data))
        #expect(data.flatMap(pixelSize) == pixelSize(tiff))
    }

    @Test("Browser copy (PNG + TIFF + HTML): prefers the PNG bytes")
    func browserPNGPreferredOverTIFF() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let png = pngData(.yellow, size: 5)
        let item = NSPasteboardItem()
        item.setString("<img src=\"https://example.com/a.png\">", forType: .html)
        item.setData(tiffData(.gray, size: 9), forType: .tiff)
        item.setData(png, forType: .png)
        write(item, to: pb)

        #expect(NoteClipboardImage.imageData(from: pb) == png)
    }

    // MARK: - Text paste stays text

    @Test("Plain text clipboard: no image")
    func plainTextHasNoImage() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        pb.setString("Reunião às 10h", forType: .string)

        #expect(!NoteClipboardImage.containsImage(in: pb))
        #expect(NoteClipboardImage.imageData(from: pb) == nil)
    }

    @Test("Rich text that carries a picture of itself (Word/Pages/Numbers) stays text")
    func richTextWithPreviewImageStaysText() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let item = NSPasteboardItem()
        item.setData(Data("{\\rtf1 Lista de compras}".utf8), forType: .rtf)
        item.setString("Lista de compras", forType: .string)
        item.setData(tiffData(.white, size: 20), forType: .tiff)
        write(item, to: pb)

        #expect(!NoteClipboardImage.containsImage(in: pb))
        #expect(NoteClipboardImage.imageData(from: pb) == nil)
    }

    // MARK: - Editor integration: validation, paste(_:), ⌘V

    @Test("Edit > Paste is enabled for an image-only clipboard and paste(_:) delivers the image")
    func validationEnablesPasteForImage() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let png = pngData(.red)
        pb.setData(png, forType: .png)

        var pasted: [Data] = []
        let editor = makeEditor(pasteboard: pb) { pasted.append($0) }
        let pasteItem = NSMenuItem(title: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")

        #expect(editor.canPasteImage)
        #expect(editor.validateMenuItem(pasteItem))
        #expect(editor.validateUserInterfaceItem(pasteItem))

        editor.paste(nil)
        #expect(pasted == [png])
        #expect(editor.string.isEmpty)
    }

    @Test("Text-only clipboard does not trigger image paste")
    func textClipboardDoesNotEnableImagePaste() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        pb.setString("texto", forType: .string)

        var pasted: [Data] = []
        let editor = makeEditor(pasteboard: pb) { pasted.append($0) }
        #expect(!editor.canPasteImage)
    }

    @Test("Read-only editor never enables image paste")
    func readOnlyEditorDoesNotPasteImages() {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        pb.setData(pngData(.red), forType: .png)

        let editor = makeEditor(pasteboard: pb) { _ in }
        editor.isEditable = false
        #expect(!editor.canPasteImage)
    }

    @Test("⌘V key equivalent pastes the image when the editor is first responder; ⌘⇧V does not")
    func commandVKeyEquivalentPastesImage() throws {
        let pb = makePasteboard()
        defer { pb.releaseGlobally() }
        let png = pngData(.red)
        pb.setData(png, forType: .png)

        var pasted: [Data] = []
        let editor = makeEditor(pasteboard: pb) { pasted.append($0) }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = editor
        #expect(window.makeFirstResponder(editor))

        func keyEvent(_ flags: NSEvent.ModifierFlags, _ chars: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: window.windowNumber, context: nil,
                characters: chars, charactersIgnoringModifiers: chars,
                isARepeat: false, keyCode: 9
            ))
        }

        #expect(editor.performKeyEquivalent(with: try keyEvent(.command, "v")))
        #expect(pasted == [png])

        // ⌘⇧V (paste as plain text) is not an image paste.
        _ = editor.performKeyEquivalent(with: try keyEvent([.command, .shift], "V"))
        #expect(pasted.count == 1)
    }
}
#endif
