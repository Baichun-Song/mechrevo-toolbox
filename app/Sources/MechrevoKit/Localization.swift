import Foundation

// Looks up UI text in the app bundle's Localizable.strings (en / zh-Hans).
// Inside mrctl (standalone CLI binary) there is no bundle, so English keys pass through.
public func L(_ key: String) -> String {
    Bundle.main.localizedString(forKey: key, value: key, table: nil)
}

public func L(_ key: String, _ args: CVarArg...) -> String {
    String(format: L(key), locale: Locale.current, arguments: args)
}
