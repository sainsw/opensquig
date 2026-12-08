import OpenSquigCore
import SwiftUI

struct PresetSidebar: View {
    @Environment(AppModel.self) private var model
    @State private var renaming: UUID?

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selectedPresetID) {
            Section("Presets") {
                ForEach($model.presets) { $preset in
                    Group {
                        if renaming == preset.id {
                            TextField("Name", text: $preset.name)
                                .onSubmit { renaming = nil }
                        } else {
                            Label(preset.name, systemImage: "slider.horizontal.3")
                        }
                    }
                    .tag(preset.id)
                    .contextMenu {
                        Button("Rename") { renaming = preset.id }
                        Button("Duplicate") { model.selectedPresetID = preset.id; model.duplicateSelected() }
                        Divider()
                        Button("Delete", role: .destructive) { model.deletePreset(preset.id) }
                            .disabled(model.presets.count < 2)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { model.addPreset() } label: { Image(systemName: "plus") }
                    .help("New preset")
                Button { model.deletePreset(model.preset.id) } label: { Image(systemName: "minus") }
                    .help("Delete preset")
                    .disabled(model.presets.count < 2)
                Spacer()
                Button { FileActions.importPreset(model) } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Import an Equalizer APO or OpenSquig preset")
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
    }
}

struct HeadphonePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: HeadphoneEntry.ID?

    private var results: [HeadphoneEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let all = q.isEmpty ? model.headphoneIndex : model.headphoneIndex.filter { $0.matches(q) }
        return Array(all.prefix(500))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Choose Headphones").font(.title2.weight(.semibold))
                Spacer()
                Text("\(model.headphoneIndex.count) measurements from AutoEq")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextField("Search by model, brand, reviewer or rig", text: $query)
                .textFieldStyle(.roundedBorder)

            if model.isLoadingIndex {
                ProgressView("Loading headphone list…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(results, selection: $selection) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.name)
                        Text(entry.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(entry.id)
                }
                .onDoubleClick { choose() }
            }

            HStack {
                Button("Import File…") { dismiss(); FileActions.importMeasurement(model) }
                Button("Import Left/Right…") { dismiss(); FileActions.importStereoMeasurement(model) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Choose") { choose() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection == nil)
            }
        }
        .padding()
        .frame(width: 560, height: 520)
        .task { await model.loadIndexIfNeeded() }
    }

    private func choose() {
        guard let id = selection, let entry = model.headphoneIndex.first(where: { $0.id == id }) else { return }
        dismiss()
        Task {
            await model.load(entry)
            if model.target.name == Target.flat.name, model.measurement?.suggestedTarget != nil {
                await model.selectTarget(named: AppModel.rigTargetName)
            }
        }
    }
}

private extension View {
    /// Double-click on a List row (macOS).
    func onDoubleClick(_ action: @escaping () -> Void) -> some View {
        simultaneousGesture(TapGesture(count: 2).onEnded(action))
    }
}
