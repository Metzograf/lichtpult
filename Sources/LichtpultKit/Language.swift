import Foundation

/// Übersetzter Text. Der englische Satz ist der Schlüssel in `Languages/Localizable.xcstrings` und zugleich der Rückfall.
public func L(_ text: LocalizedStringResource) -> String { String(localized: text) }
