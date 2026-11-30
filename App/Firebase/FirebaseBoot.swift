import FirebaseAppCheck
import FirebaseCore
import FirebaseRemoteConfig
import Foundation

/// Starts Firebase only when a real GoogleService-Info.plist is bundled. Without one (a fresh
/// clone, CI, unit tests) the app runs its on-device and rules-only routes and the cloud stays off.
@MainActor
enum FirebaseBoot {
    private(set) static var isConfigured = false

    static func start() {
        guard !isConfigured, let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path), !isPlaceholder(options) else {
            return
        }
        // App Check must be set before configure(). The debug provider prints a token to the
        // console; register it in the Firebase console. The token is never committed.
        #if DEBUG
        AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        #else
        AppCheck.setAppCheckProviderFactory(AppAttestProviderFactory())
        #endif
        FirebaseApp.configure(options: options)
        isConfigured = true
    }

    /// The committed example plist uses obvious placeholders; never boot Firebase with them.
    static func isPlaceholder(_ o: FirebaseOptions) -> Bool {
        o.googleAppID.contains("REPLACE") || (o.apiKey ?? "").contains("REPLACE")
    }

    /// Fetches Remote Config and returns the active settings. Falls back to defaults on any error.
    static func fetchSettings() async -> RemoteSettings {
        guard isConfigured else { return .defaults }
        let rc = RemoteConfig.remoteConfig()
        rc.setDefaults(RemoteSettings.defaults.asDefaults)
        #if DEBUG
        // Debug builds fetch on every launch so a just-published template shows up at once;
        // release keeps the SDK's 12-hour default to stay well inside fetch quotas.
        let cfg = RemoteConfigSettings()
        cfg.minimumFetchInterval = 0
        rc.configSettings = cfg
        #endif
        do {
            let status = try await rc.fetchAndActivate()
            let model = rc[RemoteSettings.Key.cloudModelName.rawValue]
            print("[Platecard] Remote Config \(status == .successFetchedFromRemote ? "fetched" : "used cached values"): "
                  + "cloud_model_name=\(model.stringValue) (\(model.source == .remote ? "remote" : "default"))")
        } catch {
            print("[Platecard] Remote Config fetch failed, using cached or default values: \(error)")
        }
        var s = RemoteSettings()
        s.cloudModelName = rc[RemoteSettings.Key.cloudModelName.rawValue].stringValue
        s.cloudModelFallback = rc[RemoteSettings.Key.cloudModelFallback.rawValue].stringValue
        s.onDeviceEnabled = rc[RemoteSettings.Key.onDeviceEnabled.rawValue].boolValue
        s.cloudExplainEnabled = rc[RemoteSettings.Key.cloudExplainEnabled.rawValue].boolValue
        s.chunkLines = max(1, min(8, rc[RemoteSettings.Key.chunkLines.rawValue].numberValue.intValue))
        s.verdictCopyNone = RemoteSettings.sanitizedVerdictCopy(rc[RemoteSettings.Key.verdictCopyNone.rawValue].stringValue)
        s.warningBanner = rc[RemoteSettings.Key.warningBanner.rawValue].stringValue
        s.explainTool = ExplainTool(remote: rc[RemoteSettings.Key.explainTool.rawValue].stringValue)
        return s
    }
}
