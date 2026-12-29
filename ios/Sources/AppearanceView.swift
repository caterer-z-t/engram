import SwiftUI

/// Colors, light or dark, and the size of cards.
struct AppearanceView: View {
    @ObservedObject private var theme = Theme.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $theme.mode) {
                        ForEach(Theme.Mode.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                } header: { Text("Light or dark") }
                Section {
                    Swatches(standard: "Standard color", swatches: Theme.accents, choice: $theme.accent)
                    ColorPicker("Pick your own", selection: custom($theme.accent, or: .blue), supportsOpacity: false)
                } header: { Text("Buttons and highlights") }
                Section {
                    Swatches(standard: "Plain background", swatches: Theme.backgrounds, choice: $theme.background)
                    ColorPicker("Pick your own", selection: custom($theme.background, or: .gray), supportsOpacity: false)
                } header: { Text("Background") } footer: {
                    Text("Used as a soft tint, so your cards stay easy to read.").foregroundStyle(.secondary)
                }
                Section {
                    HStack {
                        Text("A").font(.footnote)
                        Slider(value: $theme.cardSize, in: 0.8...1.6, step: 0.1) { Text("Card size") }.labelsHidden()
                        Text("A").font(.title2)
                    }
                    .accessibilityElement(children: .contain)
                } header: { Text("Card size") }
                Section {
                    Button("Back to the standard look") { theme.reset() }.disabled(theme.isStandard)
                }
                #if os(iOS)
                // The Mac says this under About lueur.
                Section {
                    Link("Get the source code", destination: URL(string: "https://github.com/caterer-z-t/lueur")!)
                } header: {
                    Text("About lueur")
                } footer: {
                    Text("lueur is independent of Anki, and grateful to the people who make it. Their open source engine is what lueur is built on. Free software under the GNU AGPL, version 3 or later, without any warranty.")
                }
                #endif
            }
            .formStyle(.grouped)
            .themedBackground()
            .navigationTitle("Appearance")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheetSize(480, 600)
    }

    private func custom(_ choice: Binding<String>, or fallback: Color) -> Binding<Color> {
        Binding {
            let swatches = Theme.accents + Theme.backgrounds
            return Color(hex: choice.wrappedValue) ?? swatches.first { $0.id == choice.wrappedValue }?.color ?? fallback
        } set: {
            choice.wrappedValue = $0.hex(scheme)
        }
    }
}

/// A row of colors to choose from, starting with none.
struct Swatches: View {
    let standard: String
    let swatches: [Theme.Swatch]
    @Binding var choice: String

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
            dot("", standard, nil)
            ForEach(swatches) { dot($0.id, $0.name, $0.color) }
        }
    }

    private func dot(_ id: String, _ name: String, _ color: Color?) -> some View {
        Button { choice = id } label: {
            ZStack {
                if let color { Circle().fill(color) } else {
                    Circle().strokeBorder(.secondary, lineWidth: 1.5)
                    if choice != id { Image(systemName: "circle.slash").foregroundStyle(.secondary) }
                }
                if choice == id {
                    Image(systemName: "checkmark").fontWeight(.bold)
                        .foregroundStyle(color == nil ? Color.primary : .white)
                }
            }
            .frame(width: 32, height: 32)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(choice == id ? .isSelected : [])
        .help(name)
    }
}
