import AppKit
import AuraDiskCore
import SwiftUI

@main
struct AuraDiskApp: App {
    @StateObject private var viewModel = WorkspaceViewModel()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("AuraDisk") {
            MainWorkspaceView(viewModel: viewModel)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Scan Folder…") {
                    viewModel.openFolderPicker()
                }
                .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(after: .toolbar) {
                Button("Rescan") {
                    viewModel.rescanCurrentTarget()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.selectedTargetPath == nil || viewModel.isScanning)

                Button("Go Up") {
                    viewModel.navigateUp()
                }
                .keyboardShortcut(.upArrow, modifiers: .command)
                .disabled(viewModel.navigationStack.count <= 1)

                Button("Quick Look Selected") {
                    if let selectedID = viewModel.selectedNodeID,
                       let node = viewModel.currentNode?.findNode(id: selectedID),
                       !node.isVirtual {
                        QuickLookCoordinator.shared.preview(url: node.url)
                    }
                }
                .keyboardShortcut("y", modifiers: .command)
            }
        }
    }
}
