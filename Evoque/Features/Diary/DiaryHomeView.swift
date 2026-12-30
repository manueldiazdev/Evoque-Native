import SwiftUI

struct DiaryHomeView: View {
    @ObservedObject var model: DiaryViewModel
    let onCamera: () -> Void
    let onRoutine: () -> Void
    let onSettings: () -> Void
    let onSignOut: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Photo diary")
                    .font(.custom("PlayfairDisplay-Bold", size: 38, relativeTo: .largeTitle))
                    .accessibilityAddTraits(.isHeader)

                if let message = model.errorMessage {
                    Text(message)
                    Button("Try again") { Task { await model.load() } }
                } else if model.isLoading {
                    ProgressView("Opening diary…")
                } else if model.entries.isEmpty {
                    emptyDiary
                } else {
                    photoGrid
                }
            }
            .padding(.horizontal)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color("DiaryBackground"))
        .safeAreaInset(edge: .bottom) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(spacing: 10) { diaryActions }
                } else {
                    HStack(spacing: 10) { diaryActions }
                }
            }
            .controlSize(.large)
            .padding()
            .background(.regularMaterial)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button(action: onSettings) { Label("Settings", systemImage: "gearshape") }
                    #if DEBUG
                    if !model.entries.isEmpty {
                        Button { Task { await model.toggleBlur() } } label: {
                            Label("Toggle photo blur", systemImage: "eye.slash")
                        }
                    }
                    #endif
                    Button(action: onSignOut) { Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right") }
                } label: {
                    Image(systemName: "person.crop.circle").font(.title2)
                        .accessibilityLabel("Account options")
                }
            }
        }
    }

    private var emptyDiary: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("No photos yet").font(.headline)
            Text("Take a face photo to start your diary.")
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 56)
    }

    private var photoGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
            ForEach(model.entries) { entry in
                NavigationLink {
                    DiaryEntryView(entry: entry)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        DiaryPhotoView(entry: entry, maxPixelSize: 600)
                            .aspectRatio(0.75, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(entry.date, format: .dateTime.month(.abbreviated).day().year())
                            .font(.subheadline.weight(.medium))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Photo from \(entry.date.formatted(date: .long, time: .shortened))")
            }
        }
    }

    @ViewBuilder private var diaryActions: some View {
        Button(action: onCamera) {
            Label("Take photo", systemImage: "camera")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        Button(action: onRoutine) {
            Label("AM / PM routine", systemImage: "sun.and.horizon")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}
