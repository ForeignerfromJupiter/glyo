#if DEBUG
import DeviceDatabase
import DeviceKit
import SwiftUI

/// The setup wizard (PRD "Setup and learn mode flow"): pick the outline, press each button once, name it.
struct SetupWizardView: View {
    @Bindable var model: SetupModel

    var body: some View {
        VStack(spacing: 0) {
            StepHeader(step: model.step)
                .padding(.top, 36)   // clear of the title bar (the window draws content under it)
                .padding(.bottom, 12)
            Divider()
            Group {
                switch model.step {
                case .template: TemplateStep(model: model)
                case .confirm: ConfirmStep(model: model)
                case .name: NameStep(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
        }
        .frame(minWidth: 760, minHeight: 660)
        .onAppear { model.start() }
        .onDisappear { model.stop() }
    }
}

private struct StepHeader: View {
    let step: SetupModel.Step

    var body: some View {
        HStack(spacing: 18) {
            item(1, "Pick a shape")
            Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            item(2, "Confirm buttons")
            Image(systemName: "chevron.right").foregroundStyle(.tertiary).accessibilityHidden(true)
            item(3, "Name it")
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Step \(step.rawValue) of 3")
    }

    private func item(_ n: Int, _ title: String) -> some View {
        HStack(spacing: 6) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(n == step.rawValue ? Color.accentColor : Color.secondary.opacity(0.2)))
                .foregroundStyle(n == step.rawValue ? Color.white : Color.secondary)
            Text(title).foregroundStyle(n == step.rawValue ? .primary : .secondary)
        }
    }
}

// MARK: Step 1

private struct TemplateStep: View {
    @Bindable var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Which looks most like your \(model.device.name)?").font(.title2.weight(.semibold))
            Text("Pick the closest shape. Next you'll press each extra button once, so Glyo learns what it really sends.")
                .foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                ForEach(model.templates, id: \.id) { template in
                    card(id: template.id, title: template.name,
                         detail: template.source.replacingOccurrences(of: "Glyo setup template: ", with: "")) {
                        MouseDiagram(layout: MouseLayout.make(template: template.id, controls: nil))
                            .frame(height: 104)
                    }
                }
                card(id: SetupModel.freeLearn, title: "Mine's different", detail: "No outline: just press buttons one by one") {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.secondary)
                        .frame(height: 104)
                }
            }
            Spacer(minLength: 0)
            HStack {
                Button("Cancel") { model.cancel() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Continue") { model.beginConfirming() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func card(id: String, title: String, detail: String, @ViewBuilder picture: () -> some View) -> some View {
        let isChosen = model.chosen == id
        return Button {
            model.chosen = id
        } label: {
            VStack(spacing: 6) {
                picture()
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2)
                if model.guessed == id {
                    Text("Best guess").font(.caption2.weight(.semibold)).foregroundStyle(Color.accentColor)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 186)
            .background(RoundedRectangle(cornerRadius: 10).fill(isChosen ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isChosen ? Color.accentColor : Color.clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isChosen ? "selected" : "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

// MARK: Step 2

private struct ConfirmStep: View {
    @Bindable var model: SetupModel

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            if model.flow?.freeLearn == true {
                learnedList.frame(width: 260)
            } else {
                MouseDiagram(layout: model.layout, prompting: model.flow?.current?.id,
                             confirmed: model.confirmedIDs, skipped: model.skippedIDs) { spot in
                    // Clicking a checked or skipped part lets you do it again.
                    if model.skippedIDs.contains(spot.id) || model.confirmedIDs.contains(spot.id), !SetupFlow.preChecked.contains(spot.id) {
                        model.retry(spot.id)
                    }
                }
                .frame(width: 260, height: 360)
            }
            VStack(alignment: .leading, spacing: 14) {
                Text(model.progressText).font(.callout).foregroundStyle(.secondary)
                Text(model.promptText)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.updatesFrequently)
                if let received = model.received {
                    Label(received.text, systemImage: received.good ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(received.good ? Color.green : Color.orange)
                        .font(.callout)
                }
                NotDetectedHint(model: model)
                if let suggestion = model.suggestion {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("We found an extra button. The \(suggestion.name) shape fits your mouse better. Switch?")
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Button("Switch to \(suggestion.name)") { model.acceptSuggestion() }
                                Button("Keep \(model.templates.first { $0.id == model.chosen }?.name ?? "this shape")") { model.dismissSuggestion() }
                            }
                        }
                        .padding(4)
                    }
                }
                Text("Left click, right click and the wheel click are already known. Click a checked or crossed-out part of the drawing to do it again.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack {
                    Button("Back") { model.back() }
                    Spacer()
                    if model.flow?.isComplete == false, model.flow?.freeLearn == false {
                        Button("Skip This Button") { model.skipCurrent() }
                    }
                    Button("Continue") { model.goToName() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(model.flow?.isComplete == false && model.flow?.freeLearn == false)
                }
            }
        }
    }

    private var learnedList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Learned buttons").font(.headline)
            let flow = model.flow
            ForEach(flow?.prompts ?? [], id: \.id) { control in
                if case let .confirmed(_, input)? = flow?.outcome(control.id) {
                    Label("\(control.label ?? control.id): \(input.description)", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
            }
            if flow?.prompts.isEmpty ?? true {
                Text("Nothing yet.").foregroundStyle(.secondary)
            }
        }
    }
}

/// After a while without a press: "We can't see this button" (PRD step 4).
private struct NotDetectedHint: View {
    let model: SetupModel

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let current = model.flow?.current, context.date.timeIntervalSince(model.promptStarted) > 7 {
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("We can't see the \(model.label(for: current.id)).", systemImage: "eye.slash")
                            .font(.callout.weight(.semibold))
                        Text("Some buttons, like DPI, are handled inside the mouse and never reach the Mac.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Try Again") { model.retry(current.id) }
                            Button("Skip") { model.skipCurrent() }
                        }
                    }
                    .padding(4)
                }
            }
        }
    }
}

// MARK: Step 3

private struct NameStep: View {
    @Bindable var model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Name your mouse").font(.title2.weight(.semibold))
            Form {
                TextField("Name", text: $model.name)
                TextField("Brand", text: $model.brand)
            }
            .formStyle(.grouped)
            .frame(maxHeight: 130)
            if let entry = model.makeEntry() {
                GroupBox("What Glyo learned") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(entry.controls ?? [], id: \.id) { control in
                                HStack {
                                    Text(control.label ?? model.label(for: control.id))
                                    Spacer()
                                    Text(summary(control)).foregroundStyle(.secondary)
                                }
                                .font(.callout)
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 200)
                }
            }
            if let error = model.saveError { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            Text("Saved on this Mac as a device file. Export it to share the layout with others.")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                Button("Back") { model.back() }
                Spacer()
                Button("Export…") { model.export() }
                Button("Save") { model.save() }.keyboardShortcut(.defaultAction)
            }
        }
    }

    private func summary(_ control: DeviceEntry.Control) -> String {
        if control.hidppControlId != nil { return "Logitech button (over HID++)" }
        if control.hardwareOnly == true { return "Handled inside the mouse" }
        if let key = control.keyCode { return "Sends \(KeyNames.name(keyCode: key))" }
        if let n = control.cgButton { return "Mouse button \(n + 1)" }
        if control.kind == .wheel { return control.axis == .horizontal ? "Sideways scroll" : "Scroll" }
        return ""
    }
}
#endif
