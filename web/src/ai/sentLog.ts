// "What was sent": one entry per model call, with the exact payload of every cloud call. The
// allergy profile never appears here because it is never part of any call.
export type Where = "onDevice" | "cloud";

export interface SentEntry {
  id: number;
  task: string;
  where: Where;
  at: Date;
  ms: number;
  /** exact text sent (cloud) or the text the on-device model saw (kept for transparency) */
  text: string;
  /** object URL of the photo thumbnail when a photo was part of the call */
  thumb?: string;
}

type Listener = (entries: readonly SentEntry[]) => void;
const entries: SentEntry[] = [];
const listeners = new Set<Listener>();
let next = 1;

export function record(e: Omit<SentEntry, "id" | "at">): SentEntry {
  const full = { ...e, id: next++, at: new Date() };
  entries.unshift(full);
  for (const l of listeners) l(entries);
  return full;
}

export function subscribe(l: Listener): () => void {
  listeners.add(l);
  l(entries);
  return () => listeners.delete(l);
}

export const allEntries = (): readonly SentEntry[] => entries;
