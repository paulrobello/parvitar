// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

/// What the user has to do next to get the Parvitar camera working.
struct ExtensionSetupGuideModel: Equatable {
    enum Phase: Equatable {
        case needsAppInApplications
        case readyToInstall
        case installing
        case awaitingApproval
        case failed
        case needsUpdate
        case ready
    }

    struct Step: Equatable, Identifiable {
        enum Status {
            case pending
            case current
            case done
            case failed
        }

        let title: String
        let detail: String?
        let status: Status

        var id: String { title }
    }

    let phase: Phase
    let headline: String
    let steps: [Step]

    /// Nil while the extension state is still unknown, so a healthy install does not flash a setup guide at launch.
    static func make(
        installState: ExtensionInstaller.InstallState,
        isRunningFromApplications: Bool,
        hasResolvedStatus: Bool,
        needsUpdate: Bool
    ) -> ExtensionSetupGuideModel? {
        guard hasResolvedStatus else {
            return nil
        }

        guard isRunningFromApplications else {
            return ExtensionSetupGuideModel(
                phase: .needsAppInApplications,
                headline: "Parvitar must be in the Applications folder",
                steps: [
                    Step(
                        title: "Move Parvitar to the Applications folder",
                        detail: "Drag Parvitar into Applications, then quit and reopen it from there.",
                        status: .current
                    ),
                    Step(title: "Install the camera extension", detail: nil, status: .pending),
                    Step(title: approveTitle, detail: nil, status: .pending)
                ]
            )
        }

        switch installState {
        case .failed:
            return ExtensionSetupGuideModel(
                phase: .failed,
                headline: "Installation failed",
                steps: [Step(title: "Install the camera extension", detail: nil, status: .failed)]
                    + afterInstallSteps
            )
        case .awaitingApproval:
            return ExtensionSetupGuideModel(
                phase: .awaitingApproval,
                headline: "Approve Parvitar in System Settings",
                steps: [
                    Step(title: "Install the camera extension", detail: nil, status: .done),
                    Step(title: approveTitle, detail: approvalPath, status: .current),
                    Step(title: chooseTitle, detail: nil, status: .pending)
                ]
            )
        case .installing:
            return ExtensionSetupGuideModel(
                phase: .installing,
                headline: "Setting up the Parvitar camera",
                steps: [Step(title: "Installing the camera extension", detail: nil, status: .current)]
                    + afterInstallSteps
            )
        case .installed:
            guard needsUpdate else {
                return ExtensionSetupGuideModel(
                    phase: .ready,
                    headline: "Parvitar camera is ready",
                    steps: [Step(title: chooseTitle, detail: chooseDetail, status: .current)]
                )
            }
            return ExtensionSetupGuideModel(
                phase: .needsUpdate,
                headline: "Update the camera extension",
                steps: [
                    Step(
                        title: "Install the camera extension",
                        detail: "Click Install Extension to replace the installed build with the one bundled in this app.",
                        status: .current
                    )
                ] + afterInstallSteps
            )
        case .unknown, .uninstalled, .uninstalling:
            return ExtensionSetupGuideModel(
                phase: .readyToInstall,
                headline: "Set up the Parvitar camera",
                steps: [
                    Step(
                        title: "Install the camera extension",
                        detail: "Click Install Extension. macOS may ask you to allow it.",
                        status: .current
                    )
                ] + afterInstallSteps
            )
        }
    }

    private static let approveTitle = "Approve Parvitar in System Settings"
    private static let approvalPath = "Go to General > Login Items & Extensions and turn on Parvitar under Camera Extensions."
    private static let chooseTitle = "Choose “\(ParvitarConstants.cameraDeviceName)” in your video app"
    private static let chooseDetail = "Select it as the camera in Zoom, Teams or your browser."

    /// Steps the user has not reached yet. Their instructions appear once they become current.
    private static var afterInstallSteps: [Step] {
        [
            Step(title: approveTitle, detail: nil, status: .pending),
            Step(title: chooseTitle, detail: nil, status: .pending)
        ]
    }
}
