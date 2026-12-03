import SwiftUI

@main
struct FamilientischApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch model.phase {
            case .loggedOut:
                LoginView()
            case .loggedIn:
                MainView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, model.phase == .loggedIn {
                Task {
                    await model.refresh()
                    await model.updateReminders()
                }
            }
        }
        .alert("Hinweis", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
