import Foundation

/// Translated text. The English sentence is the key in `Languages/Localizable.xcstrings` and also the fallback.
public func L(_ text: LocalizedStringResource) -> String { String(localized: text) }
