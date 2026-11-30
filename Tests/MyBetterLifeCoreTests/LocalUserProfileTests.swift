import Foundation
import Testing
#if canImport(CoreGraphics) && canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif
@testable import MyBetterLifeCore

@Suite("LocalUserProfile Avatar")
struct LocalUserProfileAvatarTests {

    @Test("Persists avatar image data in UserDefaults and restores it across launches")
    @MainActor
    func persistsAndReloadsAvatarImageData() {
        let suiteName = "mbl.profile.avatar.persist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let profile = LocalUserProfile(defaults: defaults)
        #expect(profile.avatarImageData == nil)

        let sampleData = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46])
        profile.setAvatarImageData(sampleData)

        #expect(profile.avatarImageData == sampleData)
        #expect(defaults.data(forKey: LocalUserProfile.avatarImageDataKey) == sampleData)

        let relaunched = LocalUserProfile(defaults: defaults)
        #expect(relaunched.avatarImageData == sampleData)
    }

    @Test("Removes avatar image data from memory and UserDefaults")
    @MainActor
    func removesAvatarImageData() {
        let suiteName = "mbl.profile.avatar.remove.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let sampleData = Data("avatar-bytes".utf8)
        let profile = LocalUserProfile(defaults: defaults)
        profile.setAvatarImageData(sampleData)
        #expect(profile.avatarImageData == sampleData)

        profile.removeAvatar()
        #expect(profile.avatarImageData == nil)
        #expect(defaults.data(forKey: LocalUserProfile.avatarImageDataKey) == nil)

        let relaunched = LocalUserProfile(defaults: defaults)
        #expect(relaunched.avatarImageData == nil)
    }

    @Test("Setting empty avatar data clears the stored avatar")
    @MainActor
    func emptyAvatarDataClearsAvatar() {
        let suiteName = "mbl.profile.avatar.empty.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let profile = LocalUserProfile(defaults: defaults)
        profile.setAvatarImageData(Data("initial".utf8))
        #expect(profile.avatarImageData != nil)

        profile.setAvatarImageData(Data())
        #expect(profile.avatarImageData == nil)
        #expect(defaults.data(forKey: LocalUserProfile.avatarImageDataKey) == nil)
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    @Test("Prepares avatar image by center-cropping and downscaling to a square JPEG")
    func preparesSquareDownscaledJPEG() throws {
        let rawPNG = try makeSyntheticPNG(width: 600, height: 400)
        let prepared = LocalUserProfile.prepareAvatarImageData(from: rawPNG, maxDimension: 256, compressionQuality: 0.85)
        let jpegData = try #require(prepared)

        let source = try #require(CGImageSourceCreateWithData(jpegData as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 256)
        #expect(image.height == 256)

        // Invalid bytes return nil
        #expect(LocalUserProfile.prepareAvatarImageData(from: Data("not-an-image".utf8)) == nil)
    }

    private func makeSyntheticPNG(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1.0))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cgImage = try #require(context.makeImage())

        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data as CFMutableData, "public.png" as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
    #endif
}
