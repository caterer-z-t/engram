import SwiftUI

/// Finds cards in every deck.
struct BrowseView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        NavigationStack {
            CardList(text: text)
                .searchable(text: $text, prompt: "Words, tag:name or deck:name")
                .navigationTitle("Cards")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
        }
        .sheetSize(640, 600)
    }
}
