//
//  SettingsView.swift
//  SnifLeaf-macOS
//
//  Created by Hg Q. on 12/6/25.
//

import SwiftUI

struct SettingsView: View {
    @AppStorage(AppearanceStorageKey.mode) private var appearance: AppearanceMode = .defaultMode
    @AppStorage(AppearanceStorageKey.highContrast) private var highContrast = false

    var body: some View {
        Form {
            // Notifications are not implemented yet, so the toggle stays hidden.

            Section(header: Text("Appearance")) {
                Picker("Theme", selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Increase contrast", isOn: $highContrast)
                    .toggleStyle(.switch)
            }

            Section(header: Text("About SnifLeaf")) {
                HStack {
                    Text("Version")
                    Spacer()
                    Text("1.0.0")
                }
                Link("Visit GitHub Repository", destination: URL(string: "https://github.com/hgq287/SnifLeaf")!)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
    }
}

// MARK: - Preview
struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .previewDisplayName("Settings View")
    }
}
