import SwiftUI

/// The small window behind "Report a Problem…" and "Request a Feature…". Nothing leaves the Mac from here:
/// the buttons open a filled-in GitHub issue or email, and the person sends it themselves.
struct FeedbackView: View {
    let kind: Feedback.Kind
    /// Versions, Mac model and mice, built fresh when the window opens.
    let aboutThisMac: String
    let close: () -> Void

    @State private var summary = ""
    @State private var details = ""
    @State private var includeAbout = true

    private var heading: String {
        switch kind {
        case .problem: "What went wrong?"
        case .feature: "What would you like Glyo to do?"
        }
    }
    private var summaryPrompt: String {
        switch kind {
        case .problem: "In a few words, e.g. \"Scrolling stutters in Safari\""
        case .feature: "In a few words, e.g. \"Switch Spaces by holding a button\""
        }
    }
    private var detailsLabel: String {
        switch kind {
        case .problem: "What did you do, what did you expect, and what happened instead?"
        case .feature: "When would you use it? What do you do today instead?"
        }
    }
    private var canSend: Bool { !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var about: String? { includeAbout ? aboutThisMac : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(heading).font(.title2.weight(.semibold))
            TextField(summaryPrompt, text: $summary)
                .textFieldStyle(.roundedBorder)
            VStack(alignment: .leading, spacing: 6) {
                Text(detailsLabel).foregroundStyle(.secondary)
                TextEditor(text: $details)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))
                    .frame(minHeight: 110)
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Include details about this Mac", isOn: $includeAbout)
                if includeAbout {
                    Text(aboutThisMac)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                }
            }
            Text("Glyo doesn't send anything by itself. This opens a filled-in page in your browser or a message in Mail. You can check it there, then send.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                if Feedback.email != nil {
                    Button("Send by Email") {
                        open(Feedback.emailURL(kind, summary: summary, details: details, about: about))
                    }
                    .disabled(!canSend)
                }
                Button("Send on GitHub") {
                    let form = Feedback.gitHubURLFitting(kind, summary: summary, details: details, about: about)
                    if form.shortened {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(summary + "\n\n" + details, forType: .string)
                    }
                    open(form.url)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSend)
            }
            if Feedback.email == nil {
                Text("Sending on GitHub needs a free GitHub account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func open(_ url: URL?) {
        // Keep the window (and what was typed) if nothing could open it.
        guard let url, NSWorkspace.shared.open(url) else { return }
        close()
    }
}
