public import Foundation

/// Looks `value` up in the caller's module catalog: `#bundle` expands at the call site.
public func L(_ value: String.LocalizationValue, bundle: Bundle = #bundle) -> String {
    String(localized: value, bundle: bundle)
}
