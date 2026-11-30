import { describe, expect, it } from "vitest";
import { fold, isCJK } from "../../src/engine/normalizer";

describe("Normalizer", () => {
  it("testFoldsAccentsAndCase", () => {
    expect(fold("Jamón IBÉRICO")).toBe("jamon iberico");
    expect(fold("Tortilla española")).toBe("tortilla espanola");
  });

  it("testKatakanaBecomesHiragana", () => {
    expect(fold("エビ")).toBe(fold("えび"));
  });

  it("testHalfWidthKatakanaFolds", () => {
    expect(fold("ｴﾋﾞ")).toBe(fold("えび"));
  });

  it("testJapaneseVoicingMarksSurvive", () => {
    // ご (go) and こ (ko) are different words; stripping the dakuten would merge them.
    expect(fold("ごま")).not.toBe(fold("こま"));
  });

  it("testDetectsCJK", () => {
    expect(isCJK("海老天ぷら")).toBe(true);
    expect(isCJK("Gambas al ajillo")).toBe(false);
  });
});
