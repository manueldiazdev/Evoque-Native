import Foundation

struct ProductDraft: Identifiable {
    let id = UUID()
    var name = ""
    var ingredients = ""

    var product: RoutineProduct {
        let label = ingredients.trimmingCharacters(in: .whitespacesAndNewlines)
        return RoutineProduct(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            ingredients: label.isEmpty ? nil : label
        )
    }
}

struct RoutineDraft {
    var period: RoutinePeriod
    var photoIDs: [String] = []
    var productRows = [ProductDraft()]
    var noProducts = false
    var notes = ""

    init(period: RoutinePeriod = Calendar.current.component(.hour, from: Date()) < 12 ? .am : .pm) {
        self.period = period
    }

    init(restoring pending: PendingRoutine) {
        period = pending.period
        photoIDs = pending.photoIDs
        noProducts = pending.products.isEmpty
        if !noProducts {
            productRows = pending.products.map { ProductDraft(name: $0.name, ingredients: $0.ingredients ?? "") }
        }
        notes = pending.notes
    }

    var products: [RoutineProduct] { noProducts ? [] : productRows.map(\.product) }
    var trimmedNotes: String { notes.trimmingCharacters(in: .whitespacesAndNewlines) }

    func matches(_ pending: PendingRoutine) -> Bool {
        period == pending.period && photoIDs == pending.photoIDs &&
            trimmedNotes == pending.notes && products == pending.products
    }

    var validationError: String? {
        guard (1...3).contains(photoIDs.count) else { return "Choose one to three face photos." }
        if !noProducts && (products.isEmpty || products.contains(where: { $0.name.isEmpty })) {
            return "Name each product or select No products used."
        }
        return nil
    }

    mutating func selectPhoto(_ id: String) {
        if let index = photoIDs.firstIndex(of: id) {
            photoIDs.remove(at: index)
        } else {
            addPhoto(id)
        }
    }

    mutating func addPhoto(_ id: String) {
        guard photoIDs.count < 3, !photoIDs.contains(id) else { return }
        photoIDs.append(id)
    }
}
