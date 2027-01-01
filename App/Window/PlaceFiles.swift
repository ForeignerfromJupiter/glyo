import AppKit
import GlyoModel
import Profiles
import UniformTypeIdentifiers
import WindowLogic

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

    func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.type, UTType(filenameExtension: ProfileTransfer.legacyFileExtension) ?? .json, .json]
        panel.prompt = "Load"
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    /// Nothing is added before the question is answered.
    func load(_ url: URL) {
        do {
            loading = LoadedPlaces(try ProfileTransfer.preview(Data(contentsOf: url), existingNames: Set(store.settings.profiles.map(\.name))))
            toggle(.load)
        } catch {
            problem = (error as? ProfileTransfer.ImportError)?.description ?? "The file couldn’t be read. \(error.localizedDescription)"
        }
    }

    func finishLoading(keepRisky: Bool) {
        closeList()
        if let loading { make(loading.change(keepRisky: keepRisky, in: store.settings)) }
        loading = nil
    }
}
