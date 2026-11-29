// Strict upload key validation. Clients never choose an arbitrary bucket/key;
// the Worker derives the bucket from the validated prefix and authenticated uid.
import type { R2BucketName } from "./r2";

export interface ParsedUploadKey {
  bucket: R2BucketName;
  uid: string;
  universityId: string | null;
  extension: string;
  mimeType: string;
  video: boolean;
}

const ID = "[A-Za-z0-9_-]{1,128}";
const UUID = "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}";
const MIME_BY_EXT: Record<string, string> = {
  jpg: "image/jpeg",
  jpeg: "image/jpeg",
  png: "image/png",
  webp: "image/webp",
  heic: "image/heic",
  mp4: "video/mp4",
  webm: "video/webm",
};

const RULES: { pattern: RegExp; bucket: R2BucketName; university: boolean; video: boolean }[] = [
  { pattern: new RegExp(`^banners/(${ID})/(${UUID})\\.(jpg|jpeg|png|webp|heic)$`), bucket: "public", university: false, video: false },
  { pattern: new RegExp(`^products/(${ID})/(${UUID})\\.(jpg|jpeg|png|webp|heic)$`), bucket: "public", university: false, video: false },
  { pattern: new RegExp(`^profiles/(${ID})/(${UUID})\\.(jpg|jpeg|png|webp|heic)$`), bucket: "public", university: false, video: false },
  { pattern: new RegExp(`^community/(${ID})/(${ID})/(${UUID})\\.(jpg|jpeg|png|webp|heic)$`), bucket: "community", university: true, video: false },
  { pattern: new RegExp(`^uniqsnap/(${ID})/(${UUID})\\.(jpg|jpeg|png|webp|mp4|webm)$`), bucket: "ephemeral", university: false, video: true },
];

export function parseUploadKey(key: string): ParsedUploadKey | null {
  if (!key || key.length > 500 || key.includes("..") || key.includes("\\")) return null;
  for (const rule of RULES) {
    const match = rule.pattern.exec(key);
    if (!match) continue;
    const extension = (match[match.length - 1] ?? "").toLowerCase();
    const uid = rule.university ? (match[2] ?? "") : (match[1] ?? "");
    const universityId = rule.university ? (match[1] ?? "") : null;
    return {
      bucket: rule.bucket,
      uid,
      universityId,
      extension,
      mimeType: MIME_BY_EXT[extension] ?? "",
      video: rule.video,
    };
  }
  return null;
}

export function maxUploadBytes(mimeType: string): number {
  return mimeType.startsWith("video/") ? 25 * 1024 * 1024 : 10 * 1024 * 1024;
}

export function validateUploadKey(args: {
  key: string;
  uid: string;
  universityId: string | null;
  contentType: string;
  sizeBytes: number;
}): ParsedUploadKey {
  const parsed = parseUploadKey(args.key);
  if (!parsed) throw new Error("Invalid upload key prefix");
  if (parsed.uid !== args.uid) throw new Error("Upload key does not belong to the signed-in user");
  if (parsed.universityId && parsed.universityId !== args.universityId) {
    throw new Error("Upload key does not match the signed-in university");
  }
  if (parsed.mimeType !== args.contentType) throw new Error("Content type does not match the file extension");
  if (!args.sizeBytes || args.sizeBytes > maxUploadBytes(parsed.mimeType)) {
    throw new Error("File size is outside the allowed limit");
  }
  return parsed;
}
