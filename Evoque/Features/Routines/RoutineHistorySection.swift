import SwiftUI

struct RoutineHistorySection: View {
    @ObservedObject var model: RoutineViewModel

    var body: some View {
        Section {
            if let error = model.historyError {
                RoutineErrorView(message: error)
            }
            if model.entries.isEmpty && model.historyError == nil {
                if model.fetchingHistory {
                    ProgressView("Loading routines…")
                } else {
                    Text("Your submitted routines will appear here.").foregroundStyle(.secondary)
                }
            }
            ForEach(model.entries, id: \.id) { entry in
                DisclosureGroup(isExpanded: expansion(for: entry.id)) {
                    RoutineEntryDetails(entry: entry)
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(entry.capturedAt.formatted(date: .abbreviated, time: .omitted)) · \(entry.period.rawValue)")
                            .font(.headline)
                        Text("\(entry.capturedAt.formatted(date: .omitted, time: .shortened)) · \(statusLabel(for: entry))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            }
        } header: {
            HStack {
                Text("Recent routines")
                Spacer()
                Button("Refresh", action: model.refreshHistory)
                    .disabled(model.busy || model.fetchingHistory)
                    .textCase(nil)
            }
        }
    }

    private func expansion(for id: String) -> Binding<Bool> {
        Binding(
            get: { model.expandedID == id },
            set: { model.expandedID = $0 ? id : nil }
        )
    }

    private func statusLabel(for entry: RoutineEntry) -> String {
        switch entry.status {
        case .queued: "Queued"
        case .processing: "Processing"
        case .completed: "Completed"
        case .failed: "Analysis failed"
        }
    }
}

private struct RoutineEntryDetails: View {
    let entry: RoutineEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Products used").font(.headline)
                Text(entry.products.isEmpty ? "No products" : entry.products.map(\.name).joined(separator: " → "))
            }
            if !entry.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Notes").font(.headline)
                    Text(entry.notes)
                }
            }
            if let error = entry.error, !error.isEmpty { RoutineErrorView(message: error) }
            if let analysis = entry.analysis { RoutineAnalysisView(analysis: analysis) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
        .textSelection(.enabled)
    }
}

private struct RoutineAnalysisView: View {
    let analysis: RoutineAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Visible acne-like spots").font(.headline)
                Text(analysis.summary)
                bulletList(analysis.observations)
            }
            if !analysis.products.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ingredients by product").font(.headline)
                    ForEach(analysis.products.indices, id: \.self) { index in
                        let product = analysis.products[index]
                        VStack(alignment: .leading, spacing: 3) {
                            Text(product.name).font(.subheadline.bold())
                            ForEach(product.ingredients.indices, id: \.self) { index in
                                let ingredient = product.ingredients[index]
                                Text("\(ingredient.name) · \(ingredient.basis == .providedLabel ? "from your label" : "possible ingredient")")
                            }
                            if !product.note.isEmpty { Text(product.note).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(recommendationTitle).font(.headline)
                if !analysis.recommendation.target.isEmpty { Text(analysis.recommendation.target).bold() }
                Text(analysis.recommendation.rationale)
            }
            if !analysis.limitations.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Limitations").font(.headline)
                    bulletList(analysis.limitations)
                }
            }
        }
    }

    private var recommendationTitle: String {
        switch analysis.recommendation.action {
        case .keep: "Keep your routine"
        case .add: "Consider adding"
        case .remove: "Consider removing"
        case .insufficientEvidence: "More information needed"
        }
    }

    private func bulletList(_ lines: [String]) -> some View {
        ForEach(lines.indices, id: \.self) { index in
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").accessibilityHidden(true)
                Text(lines[index])
            }
        }
    }
}
