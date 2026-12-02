// Run before installing a device build: swift Scripts/verify_artwork.swift /path/to/ScrollStopper.app
import AppKit
import ImageIO

struct VerificationError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct ImageSet: Decodable {
    struct Entry: Decodable { let filename: String? }
    let images: [Entry]
}

func thumbnail(_ image: CGImage) throws -> [UInt8] {
    let side = 64
    var bytes = [UInt8](repeating: 0, count: side * side * 4)
    try bytes.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw VerificationError("Could not create comparison bitmap.")
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    return bytes
}

func verify(bundleURL: URL, catalogs: [URL]) throws {
    guard let bundle = Bundle(url: bundleURL) else { throw VerificationError("Missing bundle at \(bundleURL.path)") }
    var count = 0
    for catalog in catalogs {
        let sets = try FileManager.default.contentsOfDirectory(at: catalog, includingPropertiesForKeys: nil)
        for set in sets where set.pathExtension == "imageset" {
            let name = set.deletingPathExtension().lastPathComponent
            let manifest = try JSONDecoder().decode(ImageSet.self, from: Data(contentsOf: set.appendingPathComponent("Contents.json")))
            guard let filename = manifest.images.compactMap(\.filename).first,
                  let source = CGImageSourceCreateWithURL(set.appendingPathComponent(filename) as CFURL, nil),
                  let original = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let image = bundle.image(forResource: name),
                  let compiled = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw VerificationError("\(bundleURL.lastPathComponent): could not decode \(name)")
            }
            let expected = try thumbnail(original)
            let actual = try thumbnail(compiled)
            let totalError = zip(expected, actual).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            // Allow color conversion and compression. Missing or blank artwork must fail.
            guard compiled.width == original.width, compiled.height == original.height,
                  actual.contains(where: { $0 != 0 }), Double(totalError) / Double(actual.count) < 4 else {
                throw VerificationError("\(bundleURL.lastPathComponent): pixel comparison failed for \(name)")
            }
            count += 1
        }
    }
    guard count > 0 else { throw VerificationError("No reference art found.") }
    print("PASS \(bundleURL.lastPathComponent): \(count) compiled images decoded and compared")
}

do {
    guard CommandLine.arguments.count == 2 else { throw VerificationError("Pass the signed .app path.") }
    let app = URL(fileURLWithPath: CommandLine.arguments[1])
    let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("ScrollStopper/Resources")
    let shared = resources.appendingPathComponent("BreakArt.xcassets")
    try verify(bundleURL: app, catalogs: [resources.appendingPathComponent("Assets.xcassets"), shared])
    try verify(bundleURL: app.appendingPathComponent("PlugIns/ShieldConfiguration.appex"), catalogs: [shared])
} catch {
    FileHandle.standardError.write(Data("FAIL: \(error.localizedDescription)\n".utf8))
    exit(1)
}
