import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()
    @State private var selection: AppModel.Step?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Pipeline") {
                    ForEach(AppModel.Step.allCases) { step in
                        SidebarRowView(step: step, model: model)
                            .tag(step)
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Phototoplan")
        } detail: {
            detail
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selection ?? .capture {
        case .capture: CaptureStepView(model: model)
        case .photogrammetry: PhotogrammetryStepView(model: model)
        case .mesh: MeshStepView(model: model)
        case .plans: PlansStepView(model: model)
        case .fairing: FairingStepView(model: model)
        case .exportStep: ExportStepView(model: model)
        }
    }
}

struct SidebarRowView: View {
    let step: AppModel.Step
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.isStepDone(step) ? "checkmark.circle.fill" : step.symbol)
                .foregroundStyle(model.isStepDone(step) ? Color.green : Color.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title)
                Text(model.stepSubtitle(step))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
