import { describe, expect, it } from "vitest";
import {
  FOOD_CATEGORIES,
  SERVICE_CATEGORIES,
  isFoodCategoryKey,
  isSupportedServiceKey,
  parseServiceCategoryKeys,
} from "../services/catalog";

describe("catalogue constants", () => {
  it("seeds exactly the five food categories and no All chip", () => {
    expect(FOOD_CATEGORIES.map((c) => c.key)).toEqual([
      "breakfast", "lunch", "evening_snacks", "dinner", "others",
    ]);
    expect(isFoodCategoryKey("all")).toBe(false);
    expect(isFoodCategoryKey("evening_snacks")).toBe(true);
  });

  it("contains every supported service key", () => {
    const keys = SERVICE_CATEGORIES.map((c) => c.key);
    for (const key of [
      "food", "transport", "accommodation", "housing", "healthcare", "health",
      "jobs", "community", "uniqsnap", "kalbi_ai", "drone_delivery",
    ]) {
      expect(isSupportedServiceKey(key)).toBe(true);
    }
    expect(isSupportedServiceKey("unknown")).toBe(false);
  });

  it("normalises and validates assigned provider categories", () => {
    expect(parseServiceCategoryKeys(["food", "transport", "food"])).toEqual(["food", "transport"]);
    expect(() => parseServiceCategoryKeys([])).toThrow();
    expect(() => parseServiceCategoryKeys(["not-real"])).toThrow(/Unsupported/);
  });
});
