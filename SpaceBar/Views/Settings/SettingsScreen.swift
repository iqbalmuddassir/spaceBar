import SwiftUI

struct SettingsScreen: View {
    enum Section: String, CaseIterable, Identifiable {
        case look = "Look"
        case limits = "Limits"
        case scanning = "Scanning"

        var id: String {
            rawValue
        }
    }

    @Environment(AppModel.self) private var model
    @State private var section: Section = .look
    @State private var excludedOnAppear: Set<String> = []

    private func showMain() {
        model.screen = .main
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Settings", onBack: showMain, trailing: {
                Button("Reset") { model.settings.resetToDefaults() }
                    .buttonStyle(.glass)
            })
            Picker("Section", selection: $section) {
                ForEach(Section.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, Panel.inset)
            Form {
                switch section {
                case .look: LookSettings()
                case .limits: LimitSettings()
                case .scanning: ScanningSettings()
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .all)
        }
        .onAppear { excludedOnAppear = model.settings.excludedIDs }
        .onDisappear {
            if model.settings.excludedIDs != excludedOnAppear {
                model.applyScanningChanges()
            }
        }
    }
}

private struct LookSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SwiftUI.Section {
            HStack {
                Text("Preview")
                Spacer()
                Image(nsImage: Pill(snapshot: model.disk.snapshot, settings: settings).image())
                    .accessibilityHidden(true)
            }
            Picker("Pill style", selection: $settings.pillStyle) {
                ForEach(PillStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Show percentage instead of size", isOn: $settings.showPercentageInPill)
            Toggle("Full color only when critical", isOn: $settings.fullColorOnlyWhenCritical)
                .disabled(settings.pillStyle == .tinted)
        } header: {
            Text("Menu bar")
        }
    }
}

private struct LimitSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SwiftUI.Section {
            LabeledContent("Running low below \(percent(settings.warningFraction))") {
                Slider(
                    value: Binding(get: { settings.warningFraction }, set: { settings.setWarningFraction($0) }),
                    in: AppSettings.warningRange,
                    step: 0.01
                )
            }
            LabeledContent("Critical below \(percent(settings.criticalFraction))") {
                Slider(
                    value: Binding(get: { settings.criticalFraction }, set: { settings.setCriticalFraction($0) }),
                    in: AppSettings.criticalRange,
                    step: 0.01
                )
            }
        } header: {
            Text("Free space")
        } footer: {
            Text("The pill turns orange when running low and red when critical.")
        }
        SwiftUI.Section {
            LabeledContent("Older than \(settings.staleDays) days") {
                Slider(
                    value: Binding(get: { Double(settings.staleDays) }, set: { settings.staleDays = Int($0) }),
                    in: Double(AppSettings.staleDayRange.lowerBound) ... Double(AppSettings.staleDayRange.upperBound),
                    step: 1
                )
            }
        } header: {
            Text("Ticked for you")
        } footer: {
            Text("Caches untouched for this long are ticked when the panel opens.")
        }
    }

    private func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
}

private struct ScanningSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        SwiftUI.Section {
            Toggle("Rescan when the panel opens", isOn: $settings.rescanOnOpen)
        } footer: {
            Text("Results younger than a minute are reused.")
        }
        SwiftUI.Section("Your files") {
            ForEach(ReviewCategory.allCases) { category in
                toggle(category.title, id: category.settingsID)
            }
        }
        ForEach(TargetCategory.allCases, id: \.self) { category in
            let definitions = TargetCatalog.all.filter { $0.category == category }
            if !definitions.isEmpty {
                SwiftUI.Section {
                    ForEach(definitions, id: \.id) { definition in
                        toggle(definition.name, id: definition.id)
                    }
                } header: {
                    HStack {
                        Text(category.title)
                        Spacer()
                        let allOn = definitions.allSatisfy { settings.isIncluded($0.id) }
                        Button(allOn ? "None" : "All") {
                            definitions.forEach { settings.setIncluded(!allOn, $0.id) }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                    }
                }
            }
        }
    }

    private func toggle(_ title: String, id: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { model.settings.isIncluded(id) },
            set: { model.settings.setIncluded($0, id) }
        ))
    }
}
