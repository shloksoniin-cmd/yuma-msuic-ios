import Foundation
import UniformTypeIdentifiers

/// Supported content types for `UIDocumentPickerViewController` / SwiftUI `.fileImporter`.
/// Excludes `libopus` / `.ogg` per approved scope; includes Dolby Atmos containers.
public enum LocalMediaImporter {
    public static let allowedExtensions: Set<String> = [
        "flac", "alac", "m4a", "mp3", "aac", "wav", "aiff", "aif", "mp4", "ec3", "ac3", "ac4"
    ]

    public static var supportedContentTypes: [UTType] {
        var types: [UTType] = [.audio, .mp3, .wav, .aiff, .mpeg4Audio, .mpeg4Movie]
        for ext in ["flac", "alac", "ec3", "ac3", "ac4"] {
            if let custom = UTType(filenameExtension: ext) {
                types.append(custom)
            }
        }
        return types
    }
}
