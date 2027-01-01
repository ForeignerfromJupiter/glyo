import AppKit
import GlyoModel
import Profiles
import UniformTypeIdentifiers

/// What's different per app, in a file and back.
extension WindowModel {
    private static var type: UTType { UTType(filenameExtension: ProfileTransfer.fileExtension) ?? .json }

    func save(_ profiles: [Profile], name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.type]
        panel.nameFieldStringValue = name + "." + ProfileTransfer.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ProfileTransfer.export(profiles).write(to: url, options: .atomic)
        } catch {
            problem = "The file couldn’t be saved. \(error.localizedDescription)"
        }
    }
}
