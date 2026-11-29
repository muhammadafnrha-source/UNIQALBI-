import { describe, expect, it } from "vitest";
import { maxUploadBytes, parseUploadKey, validateUploadKey } from "../security/uploadKeys";

const uuid = "123e4567-e89b-12d3-a456-426614174000";

describe("upload key validation", () => {
  it("accepts each strict prefix and derives the bucket", () => {
    expect(parseUploadKey(`banners/u1/${uuid}.jpg`)?.bucket).toBe("public");
    expect(parseUploadKey(`products/u1/${uuid}.png`)?.bucket).toBe("public");
    expect(parseUploadKey(`profiles/u1/${uuid}.webp`)?.bucket).toBe("public");
    expect(parseUploadKey(`community/uni-a/u1/${uuid}.jpeg`)?.bucket).toBe("community");
    expect(parseUploadKey(`uniqsnap/u1/${uuid}.mp4`)?.bucket).toBe("ephemeral");
  });

  it("rejects traversal, foreign uids and unknown prefixes", () => {
    expect(parseUploadKey(`banners/u1/../${uuid}.jpg`)).toBeNull();
    expect(parseUploadKey(`banners/other/${uuid}.jpg`)).not.toBeNull();
    expect(parseUploadKey(`random/u1/${uuid}.jpg`)).toBeNull();
    expect(parseUploadKey(`community/uni-a/u1/not-a-uuid.jpg`)).toBeNull();
    expect(() => validateUploadKey({
      key: `banners/u2/${uuid}.jpg`,
      uid: "u1",
      universityId: "uni-a",
      contentType: "image/jpeg",
      sizeBytes: 100,
    })).toThrow(/does not belong/);
    expect(() => validateUploadKey({
      key: `community/uni-b/u1/${uuid}.jpg`,
      uid: "u1",
      universityId: "uni-a",
      contentType: "image/jpeg",
      sizeBytes: 100,
    })).toThrow(/university/);
  });

  it("validates MIME against extension and file size", () => {
    expect(() => validateUploadKey({
      key: `profiles/u1/${uuid}.png`,
      uid: "u1",
      universityId: "uni-a",
      contentType: "image/jpeg",
      sizeBytes: 100,
    })).toThrow(/Content type/);
    expect(() => validateUploadKey({
      key: `profiles/u1/${uuid}.png`,
      uid: "u1",
      universityId: "uni-a",
      contentType: "image/png",
      sizeBytes: maxUploadBytes("image/png") + 1,
    })).toThrow(/size/);
    expect(validateUploadKey({
      key: `uniqsnap/u1/${uuid}.webm`,
      uid: "u1",
      universityId: "uni-a",
      contentType: "video/webm",
      sizeBytes: 1000,
    }).bucket).toBe("ephemeral");
  });
});
