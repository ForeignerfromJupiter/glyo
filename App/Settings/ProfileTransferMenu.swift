#if DEBUG
import AppKit
import GlyoModel
import Profiles
import SwiftUI
import UniformTypeIdentifiers

/// Import and export for the Profiles page (PRD F7).
struct ProfileTransferMenu: View {
    @Bindable var store: SettingsStore
    @State private var pending: ProfileTransfer.Preview?
    @State private var problem: String?

    var body: some View {
        Menu {
            Button("Import Profiles…") { importFile() }
            Button("Export All Profiles…") { export(store.settings.profiles, name: "Glyo Profiles") }
                .disabled(store.settings.profiles.isEmpty)
            if !store.settings.profiles.isEmpty {
                Menu("Export One") {
                    ForEach(store.settings.profiles) { profile in
                        Button(profile.name) { export([profile], name: profile.name) }
                    }
                }
            }
        } label: {
            Label("Import or Export", systemImage: "square.and.arrow.up.on.square")
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .fixedSize()
        .alert("Import \(pending?.profiles.count ?? 0) profile\(pending?.profiles.count == 1 ? "" : "s")?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            if pending?.risky.isEmpty == false {
                Button("Import Without Them") { finish(keepRisky: false) }
                Button("Import Everything") { finish(keepRisky: true) }
            } else {
                Button("Import") { finish(keepRisky: false) }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text(message)
        }
        .alert("Couldn't import", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: {
            Text(problem ?? "")
        }
    }

    private var message: String {
        guard let pending else { return "" }
        var names = pending.profiles.map(\.name).joined(separator: ", ")
        // There's no Undo in this window.
        let old = ProfileTransfer.replaced(by: pending, in: store.settings.profiles).map(\.name).joined(separator: ", ")
        if !old.isEmpty { names += "\n\nThis replaces what you have now for \(old). To keep that, cancel and export it first." }
        guard !pending.risky.isEmpty else { return names }
        return names + "\n\nThese run code or open things on your Mac. Only keep them if you trust whoever made this file:\n"
            + pending.risky.map { "• " + $0 }.joined(separator: "\n")
    }

    private var type: UTType { UTType(filenameExtension: ProfileTransfer.fileExtension) ?? .json }

    private func export(_ profiles: [Profile], name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name + "." + ProfileTransfer.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ProfileTransfer.export(profiles).write(to: url, options: .atomic)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type, UTType(filenameExtension: ProfileTransfer.legacyFileExtension) ?? .json, .json]
        panel.prompt = "Import"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            pending = try ProfileTransfer.preview(data, into: store.settings.profiles)
        } catch let error as ProfileTransfer.ImportError {
            problem = error.description
        } catch {
            problem = error.localizedDescription
        }
    }

    private func finish(keepRisky: Bool) {
        guard let pending else { return }
        store.settings.profiles = ProfileTransfer.merging(pending, keepRisky: keepRisky, into: store.settings.profiles)
        self.pending = nil
    }
}
#endif
