// Sample menus for "Use a sample menu". Each mixes exact dish-list spellings, variant spellings the
// model has to match, and dishes that are in no list, so all three verdicts and both routes show.
import type { PackID } from "../engine/data";

export interface SampleMenu {
  id: "izakaya" | "tapas";
  title: string;
  subtitle: string;
  pack: PackID;
  text: string;
}

export const SAMPLES: SampleMenu[] = [
  {
    id: "izakaya",
    title: "Izakaya",
    subtitle: "Japanese pub menu, 14 dishes",
    pack: "ja",
    text: [
      "お品書き",
      "揚げ出し豆腐 580円",
      "鶏の唐揚げ 680円",
      "海老天ぷら 880円",
      "茶わんむし 450円",
      "ごま和え 380円",
      "焼き鳥盛り合わせ 900円",
      "たこ焼き 500円",
      "だし巻き玉子 550円",
      "冷奴 350円",
      "枝豆 300円",
      "ご飯もの",
      "親子丼 900円",
      "味噌ラーメン 950円",
      "デザート",
      "抹茶アイス 400円",
      "大福 300円",
    ].join("\n"),
  },
  {
    id: "tapas",
    title: "Tapas bar",
    subtitle: "Spanish tapas menu, 12 dishes",
    pack: "es",
    text: [
      "TAPAS",
      "Gambas al ajillo 9,50€",
      "Tortilla española 6,00€",
      "Croquetas caseras de jamón 7,50€",
      "Pulpo a la gallega 14,00€",
      "Patatas bravas 5,50€",
      "Calamares a la romana 8,00€",
      "Pimientos de padrón 6,50€",
      "Boquerones en vinagre 6,00€",
      "POSTRES",
      "Flan de huevo 4,50€",
      "Tarta de queso 5,00€",
      "Churros con chocolate 4,00€",
      "Crema catalana 4,50€",
    ].join("\n"),
  },
];
