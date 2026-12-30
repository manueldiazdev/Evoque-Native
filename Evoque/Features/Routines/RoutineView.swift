import SwiftUI

struct RoutineView: View {
    @ObservedObject private var diary: DiaryViewModel
    @StateObject private var model: RoutineViewModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingCamera = false
    @State private var confirmingDisconnect = false

    init(accountID: String, diary: DiaryViewModel) {
        self.diary = diary
        _model = StateObject(wrappedValue: RoutineViewModel(accountID: accountID))
    }

    var body: some View {
        Form {
            if !model.loaded {
                ProgressView("Loading server settings…")
            } else if model.editingServer {
                serverSettings
            } else {
                composer
                RoutineHistorySection(model: model)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color("DiaryBackground"))
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("AM / PM routine")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(model.busy)
        .toolbar {
            if model.loaded && !model.editingServer {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Server", action: model.editServer)
                        .disabled(model.busy)
                }
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraView(mode: .routine) { jpeg in
                let entry = try await diary.savePhoto(jpeg)
                model.draft.addPhoto(entry.id)
            }
        }
        .confirmationDialog("Disconnect this diary?", isPresented: $confirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect diary", role: .destructive) { Task { await model.disconnect() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the pairing and any unconfirmed upload from this device.")
        }
        .task { await model.restore() }
        .task(id: pollingRevision) {
            if pollingRevision != nil { await model.monitorHistory() }
        }
    }

    private var pollingRevision: Int? {
        guard model.loaded, !model.editingServer, !showingCamera, scenePhase == .active else { return nil }
        return model.historyRevision
    }

    private var serverSettings: some View {
        Section("Local server") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Server URL").font(.caption).foregroundStyle(.secondary)
                TextField("https://diary.example.com", text: $model.serverURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityLabel("Server URL")
            }
            SecureField("Diary token", text: $model.token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(model.busy ? "Connecting…" : "Connect") { Task { await model.pair() } }
                .disabled(model.serverURL.isEmpty || model.token.isEmpty)
            if model.connection != nil {
                Button("Cancel", action: model.cancelServerEdit)
                Button("Disconnect diary", role: .destructive) { confirmingDisconnect = true }
            }
            if let error = model.error { RoutineErrorView(message: error) }
        }
        .disabled(model.busy)
    }

    @ViewBuilder private var composer: some View {
        Section("New routine") {
            Picker("Time of day", selection: $model.draft.period) {
                Text("AM").tag(RoutinePeriod.am)
                Text("PM").tag(RoutinePeriod.pm)
            }
            .pickerStyle(.segmented)
        }
        .disabled(model.busy)

        Section {
            RoutinePhotoSelection(diary: diary, draft: $model.draft)
            Button {
                showingCamera = true
            } label: {
                Label("Take a photo", systemImage: "camera")
            }
            .disabled(model.draft.photoIDs.count >= 3)
        } header: {
            Text("Face photos · \(model.draft.photoIDs.count)/3")
        }
        .disabled(model.busy)

        RoutineProductSection(draft: $model.draft).disabled(model.busy)

        Section("Notes") {
            TextField("Routine notes (optional)", text: $model.draft.notes, axis: .vertical)
                .lineLimit(2...8)
        }
        .disabled(model.busy)

        Section {
            Text("Your server saves this routine and sends the selected photos, products, and notes to OpenAI for cosmetic feedback.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button {
                Task { await model.submit(diary: diary.entries) }
            } label: {
                HStack {
                    if model.busy { ProgressView() }
                    Text(model.busy ? "Submitting…" : model.retrying ? "Retry submission" : "Submit for analysis")
                }
            }
            .disabled(model.busy)
            if model.retrying && !model.busy {
                Text("Upload unconfirmed. Retry to retrieve or save this entry.").font(.footnote)
            }
            if let error = model.error { RoutineErrorView(message: error) }
            if model.saved {
                Label("Routine saved. Follow its analysis below.", systemImage: "checkmark.circle")
                    .font(.footnote)
            }
        }
    }
}

struct RoutineErrorView: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle")
            .font(.callout)
            .foregroundStyle(.red)
    }
}
