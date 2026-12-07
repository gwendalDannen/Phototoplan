import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()
    @State private var selection: AppModel.Step?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(AppModel.Step.allCases) { step in
                    Label(step.title, systemImage: step.symbol)
                        .tag(step)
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
