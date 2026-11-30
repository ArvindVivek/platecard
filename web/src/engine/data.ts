// The engine's data, imported from the iOS app's resources so both platforms read the same files.
import allergensJson from "../../../App/Resources/allergens.json";
import esJson from "../../../App/Resources/Packs/es.json";
import jaJson from "../../../App/Resources/Packs/ja.json";
import { AllergenTable } from "./allergenTable";
import type { AllergenTableFile, DestinationPack } from "./models";

export const ALLERGEN_FILE = allergensJson as AllergenTableFile;
export const PACKS: Record<"ja" | "es", DestinationPack> = {
  ja: jaJson as DestinationPack,
  es: esJson as DestinationPack,
};
export type PackID = keyof typeof PACKS;

let table: AllergenTable | null = null;
export const allergenTable = (): AllergenTable => (table ??= new AllergenTable(ALLERGEN_FILE));
