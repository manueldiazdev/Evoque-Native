import SwiftUI

struct RoutinePhotoSelection: View {
    @ObservedObject var diary: DiaryViewModel
    @Binding var draft: RoutineDraft

    var body: some View {
        if diary.entries.isEmpty {
            Text("Take a face photo to start your routine.").foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(diary.entries) { entry in
                        photoButton(entry)
                    }
                }
                .padding(2)
            }
        }
        // A restored upload can outlive its original photo. Keep its selection visible and removable.
        ForEach(draft.photoIDs.filter { id in !diary.entries.contains { $0.id == id } }, id: \.self) { id in
            Button("Remove missing diary photo") { draft.selectPhoto(id) }
        }
    }

    private func photoButton(_ entry: DiaryEntry) -> some View {
        let selected = draft.photoIDs.contains(entry.id)
        return Button { draft.selectPhoto(entry.id) } label: {
            DiaryPhotoView(entry: entry, maxPixelSize: 260)
                .scaledToFill()
                .frame(width: 76, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .bottomTrailing) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .padding(4)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Face photo from \(entry.date.formatted(date: .abbreviated, time: .shortened))")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .disabled(!selected && draft.photoIDs.count >= 3)
    }
}
