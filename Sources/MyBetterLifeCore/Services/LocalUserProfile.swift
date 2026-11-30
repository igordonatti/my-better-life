import Foundation
import Observation
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// Local-only user profile (no account, no login). Persists the display name and avatar photo in `UserDefaults`.
@Observable
@MainActor
public final class LocalUserProfile {
    public static let displayNameKey = "mbl.profile.displayName"
    public static let avatarImageDataKey = "mbl.profile.avatarImageData"
    public static let fallbackDisplayName = "Meu Perfil"

    /// Raw editable name (bound to the settings `TextField`). May be temporarily empty while editing.
    public var displayName: String {
        didSet { persistDisplayName() }
    }

    /// Optional local avatar image bytes (e.g. compressed square JPEG) persisted in `UserDefaults`.
    public var avatarImageData: Data? {
        didSet { persistAvatarImageData() }
    }

    @ObservationIgnored
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: Self.displayNameKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let stored, !stored.isEmpty {
            displayName = stored
        } else {
            displayName = Self.defaultDisplayName
        }

        if let storedAvatar = defaults.data(forKey: Self.avatarImageDataKey), !storedAvatar.isEmpty {
            avatarImageData = storedAvatar
        } else {
            avatarImageData = nil
        }
    }

    /// Saves avatar image data locally. Empty data clears the avatar.
    public func setAvatarImageData(_ rawData: Data) {
        guard !rawData.isEmpty else {
            removeAvatar()
            return
        }
        avatarImageData = rawData
    }

    /// Removes the locally saved avatar image.
    public func removeAvatar() {
        avatarImageData = nil
    }

    /// Center-crops, downscales to at most `maxDimension × maxDimension`, and compresses raw image bytes as JPEG.
    /// Returns `nil` if `rawData` cannot be decoded as an image.
    public nonisolated static func prepareAvatarImageData(
        from rawData: Data,
        maxDimension: Int = 256,
        compressionQuality: CGFloat = 0.85
    ) -> Data? {
        guard !rawData.isEmpty, maxDimension > 0 else { return nil }
        #if canImport(CoreGraphics) && canImport(ImageIO)
        guard let source = CGImageSourceCreateWithData(rawData as CFData, nil) else { return nil }

        // Read oriented dimensions to compute a memory-safe decode size whose shorter edge reaches maxDimension.
        var thumbnailMaxPixelSize = maxDimension
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let height = props[kCGImagePropertyPixelHeight] as? CGFloat,
           width > 0, height > 0 {
            let shortSide = min(width, height)
            let longSide = max(width, height)
            if shortSide > CGFloat(maxDimension) {
                let scaledLongSide = Int((CGFloat(maxDimension) * (longSide / shortSide)).rounded(.up))
                thumbnailMaxPixelSize = min(max(scaledLongSide, maxDimension), maxDimension * 8)
            } else {
                thumbnailMaxPixelSize = Int(longSide.rounded(.up))
            }
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(thumbnailMaxPixelSize, 1)
        ]

        guard let orientedImage = CGImageSourceCreateThumbnailAtIndex(source, 0, decodeOptions as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }

        let imgWidth = orientedImage.width
        let imgHeight = orientedImage.height
        guard imgWidth > 0, imgHeight > 0 else { return nil }

        let squareSide = min(imgWidth, imgHeight)
        let cropRect = CGRect(
            x: (imgWidth - squareSide) / 2,
            y: (imgHeight - squareSide) / 2,
            width: squareSide,
            height: squareSide
        )
        let cropped = orientedImage.cropping(to: cropRect) ?? orientedImage

        let finalSide = min(squareSide, maxDimension)
        let finalImage: CGImage
        if cropped.width != finalSide || cropped.height != finalSide {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let context = CGContext(
                data: nil,
                width: finalSide,
                height: finalSide,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            context.interpolationQuality = .high
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: finalSide, height: finalSide))
            guard let resized = context.makeImage() else { return nil }
            finalImage = resized
        } else {
            finalImage = cropped
        }

        let outputData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            outputData as CFMutableData,
            "public.jpeg" as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let encodeOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: min(max(compressionQuality, 0.1), 1.0)
        ]
        CGImageDestinationAddImage(destination, finalImage, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return outputData as Data
        #else
        return rawData
        #endif
    }

    /// Name to show in the UI; falls back to the system/default name when the field is empty.
    public var resolvedDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Self.defaultDisplayName : trimmed
    }

    /// "Igor Donatti" -> "ID"; "Igor" -> "IG".
    public var initials: String {
        Self.initials(for: resolvedDisplayName)
    }

    /// Default name: macOS account full name when available, otherwise "Meu Perfil".
    public static var defaultDisplayName: String {
        #if os(macOS)
        let fullName = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        return fullName.isEmpty ? fallbackDisplayName : fullName
        #else
        return fallbackDisplayName
        #endif
    }

    public nonisolated static func initials(for name: String) -> String {
        let words = name
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard let first = words.first else { return "?" }
        if words.count >= 2, let last = words.last, let a = first.first, let b = last.first {
            return (String(a) + String(b)).uppercased()
        }
        return String(first.prefix(2)).uppercased()
    }

    private func persistDisplayName() {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            // Empty name means "use the default" on the next launch.
            defaults.removeObject(forKey: Self.displayNameKey)
        } else {
            defaults.set(trimmed, forKey: Self.displayNameKey)
        }
    }

    private func persistAvatarImageData() {
        if let data = avatarImageData, !data.isEmpty {
            defaults.set(data, forKey: Self.avatarImageDataKey)
        } else {
            defaults.removeObject(forKey: Self.avatarImageDataKey)
        }
    }
}

/// Version metadata read from the running bundle's `Info.plist`.
public enum AppVersionInfo {
    public static let fallbackShortVersion = "1.0.0"
    public static let fallbackBuildNumber = "1"

    /// Marketing version (`CFBundleShortVersionString`), e.g. "1.0.0".
    public static var shortVersion: String {
        infoString("CFBundleShortVersionString") ?? fallbackShortVersion
    }

    /// Build number (`CFBundleVersion`), e.g. "1".
    public static var buildNumber: String {
        infoString("CFBundleVersion") ?? fallbackBuildNumber
    }

    /// "1.0.0 (1)"
    public static var fullVersion: String {
        "\(shortVersion) (\(buildNumber))"
    }

    private static func infoString(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
