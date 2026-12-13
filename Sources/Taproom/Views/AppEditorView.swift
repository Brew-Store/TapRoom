// AppEditorView.swift
//
// Taproom v1.0.0 — edit one app: identity, download, icon,
// description, screenshots, and the payment route (free /
// external checkout / in-app checkout / Patreon), emitting
// exactly the fields BrewStore's parser reads.

import SwiftUI

struct AppEditorView: View {
    @Binding var app: TapApp
    @State private var priceText: String = ""
    @State private var sizeText: String = ""

    var body: some View {
        Form {
            Section("App") {
                TapField(label: "Name", text: $app.name,
                         placeholder: "Example App")
                TapField(label: "Bundle ID", text: $app.bundleID,
                         placeholder: "com.example.app",
                         keyboard: .URL, autocapitalization: .never)
                TapField(label: "Developer", text: $app.developerName,
                         placeholder: "Your name")
                TapField(label: "Subtitle", text: $app.subtitle,
                         placeholder: "A short tagline")
                TapField(label: "Category", text: $app.category,
                         placeholder: "Utilities")
            }
            Section {
                TapField(label: "Version", text: $app.version,
                         placeholder: "1.2.3",
                         keyboard: .decimalPad, autocapitalization: .never)
                DatePicker("Version date",
                           selection: Binding(
                               get: { app.versionDate ?? Date() },
                               set: { app.versionDate = $0 }),
                           displayedComponents: .date)
                TapField(label: "Minimum iOS version",
                         text: $app.minimumOSVersion,
                         placeholder: "17.0",
                         keyboard: .decimalPad, autocapitalization: .never)
                TapField(label: "File size (bytes)", text: $sizeText,
                         placeholder: "12345678",
                         keyboard: .numberPad, autocapitalization: .never)
                    .onChange(of: sizeText) { _, newValue in
                        app.sizeBytes = Int64(
                            newValue.filter { $0.isNumber })
                    }
                if let size = app.sizeBytes, size > 0 {
                    TapNote(text: "Shown in BrewStore as \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).")
                }
            } header: {
                Text("Version")
            }
            Section {
                TapField(label: "Download URL (.ipa / .tipa)",
                         text: $app.downloadURL,
                         placeholder: "https://example.com/app-1.2.3.ipa",
                         keyboard: .URL, autocapitalization: .never)
            } header: {
                Text("Download")
            } footer: {
                Text("Where the IPA file is hosted — for example a GitHub release asset. TapRoom does not host IPA files; this link must point straight at the file.")
            }
            Section("Icon") {
                TapIconEditor(name: app.name,
                              iconURL: $app.iconURL,
                              iconFileName: $app.iconFileName)
            }
            Section("Description") {
                TapLongField(label: "Description (app page)",
                             text: $app.appDescription)
                TapLongField(label: "Version notes (what changed)",
                             text: $app.versionDescription,
                             minHeight: 70)
            }
            Section {
                ForEach(app.screenshots.indices, id: \.self) { index in
                    HStack {
                        TextField("https://example.com/shot.png",
                                  text: $app.screenshots[index])
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.footnote)
                        Button(role: .destructive) {
                            app.screenshots.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    app.screenshots.append("")
                } label: {
                    Label("Add screenshot URL", systemImage: "plus.circle")
                }
            } header: {
                Text("Screenshots")
            } footer: {
                Text("Image URLs shown as the gallery on the app page. Host them anywhere public — the same GitHub repo works.")
            }
            paymentSection
        }
        .navigationTitle(app.name.isEmpty ? "App" : app.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            priceText = app.price.map { trimmedPrice($0) } ?? ""
            sizeText = app.sizeBytes.map { String($0) } ?? ""
        }
    }

    // MARK: - Payment

    @ViewBuilder
    private var paymentSection: some View {
        Section {
            Picker("Payment", selection: $app.paymentKind) {
                ForEach(TapPaymentKind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            if app.paymentKind != .free {
                HStack(spacing: 12) {
                    TapField(label: app.paymentKind == .patreon
                                 ? "Monthly pledge" : "Price",
                             text: $priceText,
                             placeholder: "2.99",
                             keyboard: .decimalPad,
                             autocapitalization: .never)
                        .onChange(of: priceText) { _, newValue in
                            app.price = Double(
                                newValue.replacingOccurrences(
                                    of: ",", with: "."))
                        }
                    TapField(label: "Currency", text: $app.currency,
                             placeholder: "USD",
                             autocapitalization: .characters)
                        .frame(width: 90)
                }
                TapNote(text: "Button in BrewStore: “\(app.buttonText)”. Leave the price empty and the button just says “Pay”.")
            }
            switch app.paymentKind {
            case .free:
                TapNote(text: "Free apps show a Get button in BrewStore.")
            case .url, .inApp:
                TapField(label: "Checkout URL (processor-hosted)",
                         text: $app.paymentURL,
                         placeholder: "https://buy.stripe.com/…",
                         keyboard: .URL, autocapitalization: .never)
                TapField(label: "Unlock-code verification URL (optional)",
                         text: $app.paymentVerificationURL,
                         placeholder: "https://example.com/verify-purchase",
                         keyboard: .URL, autocapitalization: .never)
                if app.paymentKind == .url {
                    TapNote(text: "External route: BrewStore opens the checkout outside the app. With a verification URL, your page shows a one-time unlock code after payment and BrewStore checks it with your server (https only) — no trust button. Without one, BrewStore asks the buyer to confirm they paid.")
                } else {
                    TapNote(text: "In-app route: BrewStore loads the processor's checkout page inside the app. Card entry happens entirely on the processor's page. Configure the processor to redirect success to brewstore://payment-result?status=success and cancel to brewstore://payment-result?status=cancelled.")
                }
            case .patreon:
                TapField(label: "Patreon page URL", text: $app.patreonURL,
                         placeholder: "https://www.patreon.com/yourname",
                         keyboard: .URL, autocapitalization: .never)
                ForEach(app.patreonTiers.indices, id: \.self) { index in
                    HStack {
                        TextField("Tier name", text: $app.patreonTiers[index])
                        Button(role: .destructive) {
                            app.patreonTiers.remove(at: index)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button {
                    app.patreonTiers.append("")
                } label: {
                    Label("Add qualifying tier", systemImage: "plus.circle")
                }
                TapNote(text: "Patreon login is mandatory in BrewStore: the pledge is verified against Patreon's own API. The price is a monthly pledge. List tiers to require a specific tier; leave empty and any active pledge at or above the amount qualifies.")
            }
            if app.paymentKind != .free {
                TapNote(text: "Honesty: the Pay gate is voluntary, not DRM — the download URL is printed in the public source file, so anyone can fetch the IPA directly. Payment is a way for people to support you, not copy protection.")
            }
        } header: {
            Text("Payment")
        }
    }

    private func trimmedPrice(_ price: Double) -> String {
        if price == price.rounded() {
            return String(Int(price))
        }
        return String(price)
    }
}
