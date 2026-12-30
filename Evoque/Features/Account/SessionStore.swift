import Foundation

/// Stores only the active account identifier. A provider must confirm the account before its diary opens.
struct SessionStore {
    let defaults: UserDefaults
    let legacyAccount: () throws -> String?
    private let accountKey = "evoque.session.accountID"
    private let migratedKey = "evoque.session.importedLegacyAccount"

    init(defaults: UserDefaults = .standard, legacyAccount: @escaping () throws -> String? = {
        try LegacyEvoqueStore().accountID()
    }) {
        self.defaults = defaults
        self.legacyAccount = legacyAccount
    }

    func load() throws -> String? {
        if let account = defaults.string(forKey: accountKey) { return account }
        guard !defaults.bool(forKey: migratedKey) else { return nil }
        let account = try legacyAccount()
        save(account)
        return account
    }

    func save(_ account: String?) {
        defaults.set(account, forKey: accountKey)
        // Explicit sign-out must also prevent an old Redux session from being imported again.
        defaults.set(true, forKey: migratedKey)
    }
}
