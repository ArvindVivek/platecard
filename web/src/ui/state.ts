// Page state. The allergy profile lives in this browser's localStorage only.
import type { PackID } from "../engine/data";
import { ALLERGEN_IDS, isAllergenID, type AllergyProfile, type Route, type Verdict } from "../engine/models";
import { DEFAULT_SETTINGS, type RemoteSettings } from "../engine/remoteSettings";
import type { MenuSession } from "../flow/session";

export type Availability = LanguageModelAvailability | "unsupported" | "checking";

export interface MenuSource { label: string; kind: "sample" | "paste" | "photo" }

export interface State {
  profile: AllergyProfile;
  step: 1 | 2 | 3 | 4;
  packId: PackID;
  source: MenuSource | null;
  session: MenuSession | null;
  /** reading = waiting on the photo read; skeleton rows in the results layout */
  phase: "idle" | "reading" | "ready" | "error";
  error: string | null;
  filter: Verdict | null;
  selected: string | null;
  panel: "detail" | "sent";
  settings: RemoteSettings;
  firebaseReady: boolean;
  textModel: Availability;
  imageModel: Availability;
  online: boolean;
  /** route of the latest match call, for the badge */
  lastRoute: Route | null;
  /** short summary of the last staff card, shown in step 4 */
  lastCard: { dish: string; closing: string } | null;
}

const KEY = "platecard.profile.v1";

export function loadProfile(): AllergyProfile {
  try {
    const raw = localStorage.getItem(KEY);
    if (!raw) return { allergens: [], severe: false };
    const p = JSON.parse(raw) as { allergens?: unknown; severe?: unknown };
    const allergens = Array.isArray(p.allergens) ? ALLERGEN_IDS.filter((a) => (p.allergens as unknown[]).includes(a) && isAllergenID(a)) : [];
    return { allergens, severe: p.severe === true };
  } catch {
    return { allergens: [], severe: false };
  }
}

export function saveProfile(p: AllergyProfile): void {
  try { localStorage.setItem(KEY, JSON.stringify(p)); } catch { /* private mode: the profile lasts for this visit */ }
}

export function initialState(): State {
  const profile = loadProfile();
  return {
    profile,
    step: 1,
    packId: "ja",
    source: null,
    session: null,
    phase: "idle",
    error: null,
    filter: null,
    selected: null,
    panel: "sent",
    settings: DEFAULT_SETTINGS,
    firebaseReady: false,
    textModel: "checking",
    imageModel: "checking",
    online: typeof navigator === "undefined" ? true : navigator.onLine,
    lastRoute: null,
    lastCard: null,
  };
}
