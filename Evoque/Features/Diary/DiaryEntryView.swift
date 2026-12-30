import SwiftUI

struct DiaryEntryView: View {
    let entry: DiaryEntry
    @State private var revealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DiaryPhotoView(entry: entry, maxPixelSize: 2200, contentMode: .fit,
                           revealBlurredPhoto: revealed)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel("Diary photo")
            if entry.isBlurred {
                Button(revealed ? "Hide photo" : "Reveal photo") { revealed.toggle() }
            }
            Text(entry.date.formatted(date: .long, time: .shortened)).font(.headline)
            if !entry.notes.isEmpty { Text(entry.notes) }
            if !entry.products.isEmpty {
                Text(entry.products.map(\.name).joined(separator: ", "))
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color("DiaryBackground"))
        .navigationTitle("Diary photo")
        .navigationBarTitleDisplayMode(.inline)
    }
}
