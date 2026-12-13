// Components.swift
//
// Taproom v1.0.0 — shared view pieces: icon rendering (local
// file, then URL, then letter tile — the same fallback order
// BrewStore shows), the Get/Pay pill, and small form helpers.

import SwiftUI
import PhotosUI

/// Icon editor row: current icon, pick from Photos, or paste a
/// URL. A picked image is stored on the phone and hosted when
/// publishing to GitHub; the URL is used as-is.
struct TapIconEditor: View {
    @EnvironmentObject private var state: TapAppState
    var name: String
    @Binding var iconURL: String
    @Binding var iconFileName: String?
    @State private var photoItem: PhotosPickerItem?

    var body: some View {
        HStack(spacing: 14) {
            TapIconView(name: name, iconURL: iconURL,
                        iconFileName: iconFileName, size: 60)
            VStack(alignment: .leading, spacing: 8) {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label(iconFileName == nil ? "Pick icon image"
                                              : "Replace icon image",
                          systemImage: "photo")
                }
                if iconFileName != nil {
                    Button(role: .destructive) {
                        state.deleteIcon(fileName: iconFileName)
                        iconFileName = nil
                    } label: {
                        Label("Remove picked icon", systemImage: "trash")
                    }
                    .font(.footnote)
                }
            }
            Spacer()
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let png = image.pngData() {
                    state.deleteIcon(fileName: iconFileName)
                    iconFileName = state.saveIcon(png)
                }
                photoItem = nil
            }
        }
        TapField(label: "Icon URL (instead of a picked image)",
                 text: $iconURL,
                 placeholder: "https://example.com/icon.png",
                 keyboard: .URL,
                 autocapitalization: .never)
        if iconFileName != nil {
            TapNote(text: "The picked icon is hosted for you when you publish to GitHub. A plain export uses the icon URL instead.")
        }
    }
}

/// An app/source icon: local picked file first, then the icon
/// URL, then a letter tile on the amber gradient.
struct TapIconView: View {
    @EnvironmentObject private var state: TapAppState
    var name: String
    var iconURL: String = ""
    var iconFileName: String?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let image = state.iconImage(fileName: iconFileName, size: size) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if let url = URL(string: iconURL), !iconURL.isEmpty {
                TapRemoteIconView(url: url, size: size) { letterTile }
            } else {
                letterTile
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private var letterTile: some View {
        ZStack {
            TapTheme.gradient
            Text(String(name.trimmingCharacters(in: .whitespaces).prefix(1))
                    .uppercased())
                .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
    }
}

/// The button BrewStore would show: Get, a price, or Pay.
struct TapPricePill: View {
    var text: String
    var tint: Color = TapTheme.amber

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(tint, in: Capsule())
    }
}

/// A labelled text field row for editor forms.
struct TapField: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""
    var keyboard: UIKeyboardType = .default
    var autocapitalization: TextInputAutocapitalization = .sentences

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(autocapitalization)
                .autocorrectionDisabled(keyboard == .URL || keyboard == .emailAddress)
        }
        .padding(.vertical, 2)
    }
}

/// Multi-line text editor row.
struct TapLongField: View {
    var label: String
    @Binding var text: String
    var minHeight: CGFloat = 90

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .frame(minHeight: minHeight)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.primary.opacity(0.12), lineWidth: 1))
        }
        .padding(.vertical, 2)
    }
}

/// Plain explanatory footer text inside a form section.
struct TapNote: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
    }
}

extension View {
    /// Amber navigation tint for Taproom screens.
    func taproomTint() -> some View {
        tint(TapTheme.amber)
    }
}

/// Remote icon with a downsampled-thumbnail cache (v1.0.6).
/// AsyncImage decoded the full-size image on every row
/// appearance; with 200+ apps scrolling re-decoded constantly.
/// Rendering is unchanged: the placeholder (letter tile) shows
/// while loading and on failure, exactly as AsyncImage's
/// non-success phases did.
struct TapRemoteIconView<Placeholder: View>: View {
    var url: URL
    var size: CGFloat
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    private static var cache: NSCache<NSString, UIImage> {
        TapRemoteIconCache.shared
    }

    private var cacheKey: NSString {
        let pixels = min(max(Int(size * 3), 48), 216)
        return "\(url.absoluteString)@\(pixels)" as NSString
    }

    init(url: URL, size: CGFloat,
         @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.url = url
        self.size = size
        self.placeholder = placeholder
        _image = State(initialValue: Self.cache.object(
            forKey: "\(url.absoluteString)@\(min(max(Int(size * 3), 48), 216))" as NSString))
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: cacheKey) {
            if image != nil { return }
            if let cached = Self.cache.object(forKey: cacheKey) {
                image = cached
                return
            }
            let pixels = min(max(Int(size * 3), 48), 216)
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let thumb = TapAppState.thumbnail(data: data, maxPixels: pixels)
            else { return }
            Self.cache.setObject(thumb, forKey: cacheKey)
            image = thumb
        }
    }
}

/// Shared remote-icon thumbnail cache (NSCache is thread-safe).
private enum TapRemoteIconCache {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 600
        return cache
    }()
}
