import Foundation

/// What the router knows at the moment of a call. Note what is absent: the allergy profile.
/// It never reaches any model, on-device or cloud.
struct RoutingInputs: Equatable, Sendable {
    var onDeviceAvailable: Bool     // SystemLanguageModel.default.availability == .available
    var onDeviceEnabled: Bool       // Remote Config `on_device_enabled`
    var cloudConfigured: Bool       // a real GoogleService-Info.plist was found and Firebase started
    var cloudExplainEnabled: Bool   // Remote Config `cloud_explain_enabled`
    var online: Bool
}

/// The routing table from the README, as code. Pure so it is unit-tested offline.
enum RoutingPolicy {
    /// Menu line -> pack dish match plus English gloss.
    /// 1st on-device, 2nd cloud (dish lines only, never profile data), else spelling rules only.
    static func matchRoute(_ i: RoutingInputs) -> Route {
        if i.onDeviceAvailable && i.onDeviceEnabled { return .onDevice }
        if i.online && i.cloudConfigured { return .cloud }
        return .rules
    }

    /// "Explain this dish" needs world knowledge; the small on-device model invents recipes
    /// (it called 海老 "seaweed" in the probe), so this is cloud only. nil = button disabled.
    static func explainRoute(_ i: RoutingInputs) -> Route? {
        (i.online && i.cloudConfigured && i.cloudExplainEnabled) ? .cloud : nil
    }

    /// Why the explain button is disabled, in plain English, or nil when it works.
    static func explainUnavailableReason(_ i: RoutingInputs) -> String? {
        if !i.online { return "Needs internet" }
        if !i.cloudConfigured { return "Cloud is not set up in this build" }
        if !i.cloudExplainEnabled { return "Turned off for now" }
        return nil
    }
}
