// SettingsView.swift
//
// Taproom v1.0.0 — GitHub token (Keychain only) and about.

import SwiftUI

struct SettingsView: View {
    @State private var tokenText = ""
    @State private var hasToken = TapKeychain.hasToken
    @State private var loginName: String?
    @State private var statusMessage: String?
    @State private var isValidating = false

    var body: some View {
        Form {
            Section {
                if hasToken {
                    Label(loginName.map { "Connected as \($0)" }
                          ?? "Token saved",
                          systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Button {
                        Task { await validate() }
                    } label: {
                        if isValidating {
                            HStack {
                                ProgressView()
                                Text("Checking…")
                            }
                        } else {
                            Text("Check token")
                        }
                    }
                    .disabled(isValidating)
                    Button(role: .destructive) {
                        TapKeychain.deleteToken()
                        hasToken = false
                        loginName = nil
                        statusMessage = "Token removed from the Keychain."
                    } label: {
                        Text("Remove token")
                    }
                } else {
                    SecureField("GitHub personal access token",
                                text: $tokenText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save token") {
                        let trimmed = tokenText.trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if TapKeychain.saveToken(trimmed) {
                            hasToken = true
                            tokenText = ""
                            statusMessage = "Token saved to the Keychain."
                            Task { await validate() }
                        } else {
                            statusMessage = "The token could not be saved to the Keychain."
                        }
                    }
                    .disabled(tokenText.trimmingCharacters(
                        in: .whitespaces).isEmpty)
                }
                if let statusMessage {
                    TapNote(text: statusMessage)
                }
            } header: {
                Text("GitHub")
            } footer: {
                Text("Publishing commits source.json (and picked icons) to a repo you own. Create a token at github.com → Settings → Developer settings → Personal access tokens, with the “repo” scope. The token is stored only in this phone's Keychain, sent only to api.github.com, and never written into your repo.")
            }
            Section("About") {
                LabeledContent("TapRoom",
                               value: "\(Taproom.version) (\(Taproom.build))")
                TapNote(text: "TapRoom is the creator side of BrewStore: build, preview, check, and publish a BrewStore source from your phone. It does not host IPA files and does not sign apps — BrewStore does the signing, and your downloads stay hosted wherever you put them.")
                TapNote(text: "Free software under the GNU General Public License v3.0.")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func validate() async {
        guard let token = TapKeychain.loadToken() else {
            hasToken = false
            return
        }
        isValidating = true
        do {
            loginName = try await TapGitHubClient().login(token: token)
            statusMessage = nil
        } catch {
            loginName = nil
            statusMessage = error.localizedDescription
        }
        isValidating = false
    }
}
