import SwiftUI

/// The shopping tab: one app-wide basket (docs/shopping-basket-spec.md, section 4).
struct ShoppingView: View {
    @EnvironmentObject private var store: ShoppingStore
    @EnvironmentObject private var viewModel: ShoppingViewModel
    @EnvironmentObject private var lang: LanguageSettings

    @State private var showingAddItem = false
    @State private var productsFor: ItemReference?
    @State private var pendingClear: ClearAction?

    private enum ClearAction: Identifiable {
        case bought, all
        var id: Self { self }
    }

    /// Lets `.sheet(item:)` open the product sheet for one basket item.
    private struct ItemReference: Identifiable, Hashable {
        let id: String
    }

    private var clearTitle: String {
        guard let pendingClear else { return lang.t(.shoppingClearAll) }
        switch pendingClear {
        case .bought: return lang.t(.shoppingClearBought)
        case .all: return lang.t(.shoppingClearAll)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if store.isEmpty {
                    emptyBasket
                } else {
                    basket
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                extractionBanner
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                priceBanner
            }
            .task {
                viewModel.fillMissingProducts()
                viewModel.refreshPrices()
            }
            .navigationTitle(lang.t(.shoppingTitle))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button(lang.t(.shoppingRefreshPrices)) { viewModel.refreshPrices(force: true) }
                            .disabled(!viewModel.canRefreshPrices)
                        Button(lang.t(.shoppingClearBought)) { pendingClear = .bought }
                            .disabled(store.bought.isEmpty)
                        Button(lang.t(.shoppingClearAll), role: .destructive) { pendingClear = .all }
                    } label: {
                        Label(lang.t(.shoppingClearAll), systemImage: "ellipsis.circle")
                    }
                    .disabled(store.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddItem = true
                    } label: {
                        Label(lang.t(.shoppingAddItem), systemImage: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $showingAddItem) {
            AddItemSheet()
        }
        .sheet(item: $productsFor) { reference in
            ProductSearchSheet(itemID: reference.id)
        }
        .confirmationDialog(
            clearTitle,
            isPresented: Binding(
                get: { pendingClear != nil },
                set: { if !$0 { pendingClear = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingClear
        ) { action in
            switch action {
            case .bought:
                Button(lang.t(.shoppingClearBought), role: .destructive) { viewModel.clearBought() }
            case .all:
                Button(lang.t(.shoppingClearAll), role: .destructive) { viewModel.clearAll() }
            }
            Button(lang.t(.cancel), role: .cancel) {}
        } message: { _ in
            Text(lang.t(.shoppingClearMessage))
        }
        .alert(
            lang.t(.shoppingConsentTitle),
            isPresented: Binding(
                get: { viewModel.pendingConsentItemID != nil },
                set: { if !$0 { viewModel.declineConsent() } }
            )
        ) {
            Button(lang.t(.shoppingConsentAllow)) { viewModel.grantConsent() }
            Button(lang.t(.cancel), role: .cancel) { viewModel.declineConsent() }
        } message: {
            Text(lang.t(.shoppingConsentMessage))
        }
    }

    // MARK: - Extraction

    /// Progress of "add plan ingredients", started from a food plan (R2).
    @ViewBuilder
    private var extractionBanner: some View {
        switch viewModel.extraction {
        case .idle, .added:
            EmptyView()
        case .loadingModel:
            extractionProgressRow(current: 0, total: 1, detail: lang.t(.statusLoadingModel))
        case .reading(let current, let total):
            extractionProgressRow(current: current, total: total, detail: "")
        case .generating(let current, let total):
            extractionProgressRow(current: current, total: total, detail: lang.t(.shoppingExtractReading))
        case .failed:
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(lang.t(.shoppingExtractFailed))
                    .font(.subheadline)
                Spacer()
                Button {
                    viewModel.resetExtractionStatus()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }

    private func extractionProgressRow(current: Int, total: Int, detail: String) -> some View {
        HStack(spacing: 10) {
            ProgressView(value: Double(current), total: Double(max(total, 1)))
                .frame(maxWidth: 120)
            Text("\(current)/\(total)")
                .font(.subheadline)
                .monospacedDigit()
            if !detail.isEmpty {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(role: .cancel) {
                viewModel.cancelExtraction()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    // MARK: - Sections

    private var emptyBasket: some View {
        ContentUnavailableView {
            Label(lang.t(.shoppingTitle), systemImage: "cart")
        } description: {
            Text(lang.t(.shoppingEmpty))
        } actions: {
            Button(lang.t(.shoppingAddItem)) { showingAddItem = true }
        }
    }

    private var basket: some View {
        List {
            Section(lang.t(.shoppingToBuy)) {
                if store.toBuy.isEmpty {
                    Text(lang.t(.shoppingEmpty))
                        .foregroundStyle(.secondary)
                }
                ForEach(store.toBuy) { item in
                    BasketRow(item: item) { productsFor = ItemReference(id: item.id) }
                }
            }

            if !store.bought.isEmpty {
                Section(lang.t(.shoppingBought)) {
                    ForEach(store.bought) { item in
                        BasketRow(item: item) { productsFor = ItemReference(id: item.id) }
                    }
                }
            }
        }
        .refreshable {
            viewModel.fillMissingProducts(force: true)
            await viewModel.refreshPrices(force: true)?.value
        }
    }

    // MARK: - Prices

    /// Status of the price refresh of the chosen articles.
    @ViewBuilder
    private var priceBanner: some View {
        switch viewModel.priceRefresh {
        case .idle:
            EmptyView()
        case .updating:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(lang.t(.shoppingPriceUpdating))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.bar)
        case .failed(let error):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(lang.t(error.messageKey))
                    .font(.caption)
                Spacer()
                Button(lang.t(.shoppingRefreshPrices)) { viewModel.refreshPrices(force: true) }
                    .font(.caption)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(.bar)
        }
    }
}

// MARK: - Basket row

private struct BasketRow: View {
    let item: ShoppingItem
    let onFindProducts: () -> Void

    @EnvironmentObject private var viewModel: ShoppingViewModel
    @EnvironmentObject private var lang: LanguageSettings

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                viewModel.toggleBought(id: item.id)
            } label: {
                Image(systemName: item.isBought ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.isBought ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isBought ? lang.t(.shoppingToBuy) : lang.t(.shoppingBought))

            VStack(alignment: .leading, spacing: 6) {
                ItemNameField(item: item) { newName in
                    viewModel.rename(itemID: item.id, to: newName)
                }
                .strikethrough(item.isBought)
                .foregroundStyle(item.isBought ? .secondary : .primary)

                if let product = item.product {
                    ChosenProductView(product: product)
                } else {
                    missingProduct
                }
            }

            Spacer(minLength: 8)

            Button(role: .destructive) {
                viewModel.delete(itemID: item.id)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(lang.t(.delete))
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .leading) {
            Button {
                findProducts()
            } label: {
                Label(lang.t(.shoppingFindProducts), systemImage: "magnifyingglass")
            }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                viewModel.delete(itemID: item.id)
            } label: {
                Label(lang.t(.delete), systemImage: "trash")
            }
        }
        .contextMenu {
            Button {
                findProducts()
            } label: {
                Label(lang.t(.shoppingFindProducts), systemImage: "magnifyingglass")
            }
            Button(role: .destructive) {
                viewModel.delete(itemID: item.id)
            } label: {
                Label(lang.t(.delete), systemImage: "trash")
            }
        }
    }

    private var searchingLabel: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(lang.t(.statusWorking))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Item without a Migros article yet: the reason, and the site search as a way out.
    @ViewBuilder
    private var missingProduct: some View {
        switch viewModel.state(for: item.id) {
        case .idle:
            migrosSearchLink
        case .searching:
            searchingLabel
        case .results(let products):
            Text(lang.t(.shoppingChoose) + " (" + String(products.count) + ")")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .noResults:
            Text(lang.t(.shoppingNoProducts))
                .font(.caption)
                .foregroundStyle(.secondary)
            migrosSearchLink
        case .failed(let error):
            Text(lang.t(error.messageKey))
                .font(.caption)
                .foregroundStyle(.red)
            migrosSearchLink
        }
    }

    private var migrosSearchLink: some View {
        Group {
            if let url = ShoppingLinks.searchURL(for: item.name, language: lang.language) {
                Link(lang.t(.shoppingSearchOnMigros), destination: url)
                    .font(.caption)
            }
        }
    }

    /// Starts the Migros search for this item and shows its results.
    private func findProducts() {
        viewModel.searchProducts(for: item.id)
        onFindProducts()
    }
}

/// Inline name editor. Commits on Return; text typed in the field survives a
/// merge that renames nothing.
private struct ItemNameField: View {
    let item: ShoppingItem
    let onCommit: (String) -> Void

    @EnvironmentObject private var lang: LanguageSettings
    @State private var text: String

    init(item: ShoppingItem, onCommit: @escaping (String) -> Void) {
        self.item = item
        self.onCommit = onCommit
        _text = State(initialValue: item.name)
    }

    var body: some View {
        TextField(lang.t(.shoppingAddItem), text: $text)
            .textFieldStyle(.plain)
            .font(.body)
            .onSubmit { onCommit(text) }
            .onChange(of: item.name) { _, newValue in
                if text != newValue { text = newValue }
            }
    }
}

/// Image of a Migros article. The frame is always there, so a row does not change its shape when the
/// image arrives or when Migros sends none for this article.
private struct ProductImageView: View {
    let imageURL: URL?
    let size: CGSize

    var body: some View {
        Group {
            if let imageURL {
                AsyncImage(url: imageURL) { image in
                    image.resizable().aspectRatio(contentMode: .fit)
                } placeholder: {
                    placeholder
                }
            } else {
                placeholder
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(.secondary.opacity(0.15))
            Image(systemName: "photo")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// Product the user has for an item (spec section 4, R4): image, current price, Migros link.
private struct ChosenProductView: View {
    let product: MigrosProduct

    @EnvironmentObject private var lang: LanguageSettings

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ProductImageView(imageURL: product.imageURL, size: CGSize(width: 56, height: 48))

            VStack(alignment: .leading, spacing: 2) {
                Text(product.title)
                    .font(.subheadline)
                    .lineLimit(2)
                if let quantity = product.quantity, !quantity.isEmpty {
                    Text(quantity)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    if let price = product.price {
                        Text(ShoppingFormat.price(price))
                            .font(.subheadline)
                            .monospacedDigit()
                    } else {
                        Text(lang.t(.shoppingPriceUnknown))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if product.inStoreOnly {
                        Label(lang.t(.shoppingInStoreOnly), systemImage: "storefront")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let url = ShoppingLinks.productURL(product, language: lang.language) {
                    Link(lang.t(.shoppingOpenInMigros), destination: url)
                        .font(.caption)
                }
            }
        }
        .padding(.top, 2)
    }
}

// MARK: - Add item

private struct AddItemSheet: View {
    @EnvironmentObject private var viewModel: ShoppingViewModel
    @EnvironmentObject private var lang: LanguageSettings
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField(lang.t(.shoppingAddItem), text: $name)
                    .focused($focused)
                    .onSubmit(add)
            }
            .navigationTitle(lang.t(.shoppingAddItem))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(lang.t(.cancel)) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(lang.t(.shoppingAddItem), action: add)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .onAppear { focused = true }
    }

    private func add() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        viewModel.addItem(trimmed)
        dismiss()
    }
}

// MARK: - Product search sheet

private struct ProductSearchSheet: View {
    let itemID: String

    @EnvironmentObject private var viewModel: ShoppingViewModel
    @EnvironmentObject private var store: ShoppingStore
    @EnvironmentObject private var lang: LanguageSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch viewModel.state(for: itemID) {
                    case .idle:
                        Button(lang.t(.shoppingFindProducts)) {
                            viewModel.searchProducts(for: itemID)
                        }
                    case .searching:
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(lang.t(.statusWorking))
                                .foregroundStyle(.secondary)
                        }
                    case .results(let products):
                        ForEach(products) { product in
                            ProductChoiceRow(product: product) {
                                viewModel.choose(product, for: itemID)
                                dismiss()
                            }
                        }
                    case .noResults:
                        Text(lang.t(.shoppingNoProducts))
                            .foregroundStyle(.secondary)
                    case .failed(let error):
                        Text(lang.t(error.messageKey))
                            .foregroundStyle(.red)
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let term = itemName, !term.isEmpty {
                            Text(lang.t(.shoppingChoose))
                                .font(.caption)
                            if let url = ShoppingLinks.searchURL(for: term, language: lang.language) {
                                Link(lang.t(.shoppingOpenInMigros), destination: url)
                                    .font(.caption)
                            }
                        }
                        if showsRetry {
                            Button(lang.t(.shoppingRetry)) {
                                viewModel.searchProducts(for: itemID)
                            }
                            .font(.body)
                        }
                    }
                }
            }
            .navigationTitle(itemName ?? lang.t(.shoppingTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(lang.t(.cancel)) { dismiss() }
                }
            }
        }
        .task {
            if viewModel.state(for: itemID) == .idle {
                viewModel.searchProducts(for: itemID)
            }
        }
    }

    private var itemName: String? {
        store.items.first(where: { $0.id == itemID })?.name
    }

    private var showsRetry: Bool {
        switch viewModel.state(for: itemID) {
        case .noResults, .failed: return true
        default: return false
        }
    }
}

private struct ProductChoiceRow: View {
    let product: MigrosProduct
    let onChoose: () -> Void

    @EnvironmentObject private var lang: LanguageSettings

    var body: some View {
        Button(action: onChoose) {
            HStack(alignment: .top, spacing: 10) {
                ProductImageView(imageURL: product.imageURL, size: CGSize(width: 62, height: 54))

                VStack(alignment: .leading, spacing: 3) {
                    Text(product.title)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let quantity = product.quantity, !quantity.isEmpty {
                        Text(quantity)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 8) {
                        if let price = product.price {
                            Text(ShoppingFormat.price(price))
                                .font(.subheadline)
                                .monospacedDigit()
                        } else {
                            Text(lang.t(.shoppingPriceUnknown))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if product.inStoreOnly {
                            Label(lang.t(.shoppingInStoreOnly), systemImage: "storefront")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
