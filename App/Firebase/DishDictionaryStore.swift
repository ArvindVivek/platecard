import FirebaseAuth
import FirebaseFirestore
import Foundation

/// Reads and writes the shared dish dictionary in Firestore (contract B) behind anonymous sign-in.
/// Any failure (Firebase not configured, anonymous sign-in off, rules, network) turns the
/// dictionary off quietly with a console line; Explain then just calls the cloud as before.
@MainActor
final class DishDictionaryStore: DishDictionaryService {
    static let shared = DishDictionaryStore()

    /// False once sign-in has failed: the feature stays off for this launch.
    private(set) var enabled = true
    private var signIn: Task<Bool, Never>?

    /// Signs in anonymously once per launch. The rules require a signed-in caller and a `uid`
    /// field equal to it on create, so a bad doc can be traced to one anonymous account.
    private func ensureSignedIn() async -> Bool {
        guard enabled, FirebaseBoot.isConfigured else { return false }
        if Auth.auth().currentUser != nil { return true }
        if let signIn { return await signIn.value }
        let task = Task { @MainActor () -> Bool in
            do {
                let result = try await Auth.auth().signInAnonymously()
                print("[Platecard] dictionary: signed in anonymously (\(result.user.isAnonymous ? "anonymous" : "user"))")
                return true
            } catch {
                print("[Platecard] dictionary off: anonymous sign-in failed: \(error)")
                self.enabled = false
                return false
            }
        }
        signIn = task
        return await task.value
    }

    /// A saved recipe for this dish, or nil on a miss or any error.
    func lookup(name: String, lang: String) async -> DishDictionary.Entry? {
        guard DishDictionary.languages.contains(lang), await ensureSignedIn() else { return nil }
        let id = DishDictionary.docID(name: name, lang: lang)
        do {
            let snap = try await Firestore.firestore().collection(DishDictionary.collection).document(id).getDocument()
            guard snap.exists, let data = snap.data(),
                  var entry = DishDictionary.Entry(fields: data, name: name, lang: lang) else {
                print("[Platecard] dictionary miss \(id)")
                return nil
            }
            // Only a doc another account wrote is "another traveler's"; the rules make `uid` the creator.
            entry.isOwn = entry.uid != nil && entry.uid == Auth.auth().currentUser?.uid
            print("[Platecard] dictionary hit \(id) (saved from \(entry.platform)\(entry.isOwn ? " by this device" : ""), "
                  + "\(entry.sources.count) sources, "
                  + "\(snap.metadata.isFromCache ? "cache" : "server"))")
            return entry
        } catch {
            print("[Platecard] dictionary read failed for \(id): \(error)")
            return nil
        }
    }

    /// Saves a cloud recipe for the next traveler. Create-only: an existing doc is never changed.
    func save(_ entry: DishDictionary.Entry) async {
        guard entry.isWritable, await ensureSignedIn(), let uid = Auth.auth().currentUser?.uid else { return }
        var data = entry.fields
        data["uid"] = uid
        data["createdAt"] = FieldValue.serverTimestamp()
        do {
            try await Firestore.firestore().collection(DishDictionary.collection).document(entry.id).setData(data)
            print("[Platecard] dictionary saved \(entry.id) (\(entry.ingredients.count) ingredients, "
                  + "\(entry.hidden.count) hidden, \(entry.sources.count) sources)")
        } catch {
            print("[Platecard] dictionary write failed for \(entry.id): \(error)")
        }
    }
}
