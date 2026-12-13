// TweakEditorView.swift
//
// Taproom v1.0.0 — edit one tweak.

import SwiftUI

struct TweakEditorView: View {
    @Binding var tweak: TapTweak
    @State private var sizeText: String = ""

    var body: some View {
        Form {
            Section("Tweak") {
                TapField(label: "Name", text: $tweak.name,
                         placeholder: "Example Tweak")
                TapField(label: "Bundle ID", text: $tweak.bundleID,
                         placeholder: "com.example.tweak",
                         keyboard: .URL, autocapitalization: .never)
                TapField(label: "Version", text: $tweak.version,
                         placeholder: "1.0.0",
                         keyboard: .decimalPad, autocapitalization: .never)
                Picker("Type", selection: $tweak.type) {
                    Text("Guess from file name").tag("")
                    ForEach(TapTweak.knownTypes, id: \.self) { type in
                        Text(type).tag(type)
                    }
                }
                TapField(label: "Category", text: $tweak.category,
                         placeholder: "Tweaks")
                TapField(label: "File size (bytes)", text: $sizeText,
                         placeholder: "12345",
                         keyboard: .numberPad, autocapitalization: .never)
                    .onChange(of: sizeText) { _, newValue in
                        tweak.sizeBytes = Int64(
                            newValue.filter { $0.isNumber })
                    }
            }
            Section {
                TapField(label: "Download URL",
                         text: $tweak.downloadURL,
                         placeholder: "https://example.com/tweak-1.0.0.dylib",
                         keyboard: .URL, autocapitalization: .never)
            } header: {
                Text("Download")
            } footer: {
                Text("Where the tweak file is hosted. TapRoom does not host tweak files either.")
            }
            Section("Icon") {
                TapIconEditor(name: tweak.name,
                              iconURL: $tweak.iconURL,
                              iconFileName: $tweak.iconFileName)
            }
            Section("Description") {
                TapLongField(label: "What the tweak does",
                             text: $tweak.tweakDescription,
                             minHeight: 70)
            }
        }
        .navigationTitle(tweak.name.isEmpty ? "Tweak" : tweak.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            sizeText = tweak.sizeBytes.map { String($0) } ?? ""
        }
    }
}
