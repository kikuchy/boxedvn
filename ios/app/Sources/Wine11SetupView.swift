/*
 *  BoxedVN - iOS/iPadOS port of Boxedwine
 *  Copyright (C) 2026  The BoxedWine Team
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.  See license.txt.
 */

import SwiftUI

struct Wine11SetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var task: Task<Void, Never>?
    @State private var failedMessage: String?
    @State private var installed = false

    var onSkip: () -> Void = {}

    var body: some View {
        NavigationStack {
            Form {
                if installed {
                    Section {
                        Label("Wine 11 is ready to use.", systemImage: "checkmark.circle")
                        Button("Done") { dismiss() }
                    }
                } else {
                    Section {
                        Text("BoxedVN needs Wine to open Windows programs. "
                             + "Download the Wine 11 runtime from Boxedwine.org "
                             + "(about 217 MB). It does not include any Windows apps.")
                        if let failedMessage {
                            Text(failedMessage)
                                .foregroundStyle(.red)
                        }
                        if task != nil {
                            HStack {
                                ProgressView()
                                Text("Downloading and verifying Wine 11…")
                            }
                            Button("Cancel Download", role: .cancel) { task?.cancel() }
                        } else {
                            Button(failedMessage == nil ? "Download Wine 11" : "Try Again") {
                                startDownload()
                            }
                        }
                    } footer: {
                        Text("You can skip this now and set up Wine later in Settings → Root filesystem.")
                    }
                }
            }
            .navigationTitle("Wine 11 Setup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !installed {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Skip for Now") {
                            task?.cancel()
                            onSkip()
                            dismiss()
                        }
                    }
                }
            }
        }
        // Keep cancellation explicit; swiping a sheet away should not leave
        // a download running or dismiss the only setup entry point.
        .interactiveDismissDisabled()
        .onDisappear { task?.cancel() }
    }

    private func startDownload() {
        guard task == nil else { return }
        failedMessage = nil
        task = Task { @MainActor in
            defer { task = nil }
            do {
                try await model.downloadWine11()
                installed = true
            } catch {
                guard !Task.isCancelled else { return }
                failedMessage = error.localizedDescription
            }
        }
    }
}
