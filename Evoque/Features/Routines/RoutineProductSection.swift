import SwiftUI

struct RoutineProductSection: View {
    @Binding var draft: RoutineDraft

    var body: some View {
        Section("Products in order of use") {
            Toggle("No products used", isOn: $draft.noProducts)
            if !draft.noProducts {
                ForEach($draft.productRows) { $product in
                    let id = product.id
                    let number = (draft.productRows.firstIndex { $0.id == id } ?? 0) + 1
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Product \(number)").font(.subheadline.bold())
                            Spacer()
                            if draft.productRows.count > 1 {
                                Button("Remove", role: .destructive) {
                                    draft.productRows.removeAll { $0.id == id }
                                }
                                .font(.subheadline)
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove product \(number)")
                            }
                        }
                        TextField("Brand and product name", text: $product.name)
                            .accessibilityLabel("Product \(number) name")
                        TextField("Ingredients from the label (optional)", text: $product.ingredients, axis: .vertical)
                            .font(.subheadline)
                            .lineLimit(1...6)
                            .accessibilityLabel("Product \(number) label ingredients")
                    }
                    .padding(.vertical, 4)
                }
                if draft.productRows.count < 20 {
                    Button { draft.productRows.append(ProductDraft()) } label: {
                        Label("Add product", systemImage: "plus")
                    }
                }
            }
        }
    }
}
