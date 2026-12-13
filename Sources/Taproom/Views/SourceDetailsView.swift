// SourceDetailsView.swift
//
// Taproom v1.0.0 — source-level fields: title, subtitle,
// description, icon, identifier, website, tint colour.

import SwiftUI

struct SourceDetailsView: View {
    @Binding var project: TapProject

    private let tintPresets: [(name: String, hex: String)] = [
        ("Amber", "#FF9500"), ("Copper", "#B87333"), ("Red", "#FF3B30"),
        ("Blue", "#0A84FF"), ("Green", "#30D158"), ("Purple", "#BF5AF2"),
        ("Pink", "#FF375F"), ("Teal", "#64D2FF"),
    ]

    var body: some View {
        Form {
            Section("Source") {
                TapField(label: "Name", text: $project.title,
                         placeholder: "My Repo")
                TapField(label: "Subtitle", text: $project.subtitle,
                         placeholder: "A few favourite apps")
                TapLongField(label: "Description",
                             text: $project.projectDescription,
                             minHeight: 70)
            }
            Section("Icon") {
                TapIconEditor(name: project.title,
                              iconURL: $project.iconURL,
                              iconFileName: $project.iconFileName)
            }
            Section {
                TapField(label: "Identifier", text: $project.identifier,
                         placeholder: "com.example.myrepo",
                         keyboard: .URL, autocapitalization: .never)
                Button("Suggest from name") {
                    project.identifier = TapProject.suggestedIdentifier(
                        forTitle: project.title)
                }
                .font(.footnote)
                TapField(label: "Website", text: $project.websiteURL,
                         placeholder: "https://example.com",
                         keyboard: .URL, autocapitalization: .never)
            } header: {
                Text("Identity")
            } footer: {
                Text("The identifier is how readers tell sources apart. Changing it after people have added your source makes it look like a different source.")
            }
            Section {
                HStack(spacing: 10) {
                    ForEach(tintPresets, id: \.hex) { preset in
                        Button {
                            project.tintColorHex = preset.hex
                        } label: {
                            Circle()
                                .fill(TapTheme.color(hex: preset.hex) ?? .gray)
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle().stroke(
                                        Color.primary.opacity(
                                            project.tintColorHex == preset.hex
                                                ? 0.7 : 0.1),
                                        lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(preset.name)
                    }
                }
                .padding(.vertical, 4)
                TapField(label: "Tint colour (hex)",
                         text: $project.tintColorHex,
                         placeholder: "#FF9500",
                         autocapitalization: .never)
                if !project.tintColorHex.isEmpty {
                    Button("Clear tint", role: .destructive) {
                        project.tintColorHex = ""
                    }
                    .font(.footnote)
                }
            } header: {
                Text("Tint colour")
            } footer: {
                Text("AltStore-family readers tint the source with this colour. BrewStore uses its own palette.")
            }
            if !project.publishedURL.isEmpty {
                Section("Published at") {
                    Text(project.publishedURL)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("Source Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}
