import Foundation

/// The macOS version Menu Hike was last tried with. It relies on settings Apple doesn't document, so on any other
/// version the user decides first. Raise it only after trying the app on that version.
nonisolated enum TestedSystem {
    static let tested = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)

    /// A patch such as 27.3.1 counts as the same version.
    static func name(_ version: OperatingSystemVersion) -> String { "\(version.majorVersion).\(version.minorVersion)" }

    /// `accepted` is the version the user last chose to go on with.
    static func needsAsking(_ version: OperatingSystemVersion, accepted: String?) -> Bool {
        name(version) != name(tested) && name(version) != accepted
    }
}
