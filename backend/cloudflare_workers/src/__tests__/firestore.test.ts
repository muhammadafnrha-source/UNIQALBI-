import { beforeEach, describe, expect, it, vi } from "vitest";
import type { Env } from "../types";

vi.mock("../services/googleAuth", () => ({
  SCOPES: {
    fcm: "https://www.googleapis.com/auth/firebase.messaging",
    datastore: "https://www.googleapis.com/auth/datastore",
    cloudPlatform: "https://www.googleapis.com/auth/cloud-platform",
  },
  getGoogleAccessToken: vi.fn(async () => "svc-token"),
}));

import {
  completeDeletionJob,
  createDeletionJob,
  writeAudit,
} from "../services/firestore";
import { handleScheduled } from "../scheduled";

interface Call {
  url: string;
  init: RequestInit | undefined;
}

let calls: Call[];
let fetchMock: ReturnType<typeof vi.fn>;

const env = {
  ENVIRONMENT: "test",
  FIREBASE_PROJECT_ID: "uniqalbi-dev",
  EPHEMERAL_MEDIA: { delete: vi.fn() },
} as unknown as Env;

function jsonResponse(body: unknown, ok = true) {
  return {
    ok,
    status: ok ? 200 : 500,
    json: async () => body,
    text: async () => JSON.stringify(body),
  } as Response;
}

beforeEach(() => {
  calls = [];
  fetchMock = vi.fn(async (url: string, init?: RequestInit) => {
    calls.push({ url, init });
    if (String(url).includes(":runQuery")) {
      return jsonResponse([
        {
          document: {
            name: "projects/uniqalbi-dev/databases/(default)/documents/uniqsnap/snap-1",
            fields: {
              id: { stringValue: "snap-1" },
              r2Key: { stringValue: "uniqsnap/pending/u/snap-1.jpg" },
              expiresAt: { timestampValue: "2020-01-01T00:00:00.000Z" },
            },
          },
        },
      ]);
    }
    if (String(url).includes("deletion_jobs?pageSize=100")) {
      return jsonResponse({ documents: [] });
    }
    return jsonResponse({});
  });
  vi.stubGlobal("fetch", fetchMock);
  vi.mocked(env.EPHEMERAL_MEDIA.delete).mockReset();
});

describe("privileged Firestore helpers", () => {
  it("writes an audit entry with a service-account token and immutable fields", async () => {
    await writeAudit(env, {
      actorId: "admin-1",
      action: "user.update",
      targetType: "user",
      targetId: "user-2",
      universityId: "uni-1",
      details: { fields: "role" },
    });

    expect(calls).toHaveLength(1);
    expect(calls[0]!.url).toContain("/audit_logs?documentId=");
    expect(new Headers(calls[0]!.init?.headers).get("Authorization")).toBe(
      "Bearer svc-token",
    );
    const fields = JSON.parse(String(calls[0]!.init?.body)).fields;
    expect(fields.action.stringValue).toBe("user.update");
    expect(fields.actorId.stringValue).toBe("admin-1");
    expect(fields.targetId.stringValue).toBe("user-2");
    expect(fields.universityId.stringValue).toBe("uni-1");
    expect(JSON.parse(fields.details.stringValue)).toEqual({ fields: "role" });
    expect(fields.createdAt.timestampValue).toBeTruthy();
  });

  it("queues a deletion job with the snap id so admin retry can find it", async () => {
    const id = await createDeletionJob(env, {
      targetType: "uniqsnap",
      targetId: "snap-1",
      targetKey: "key-1",
      reason: "viewed",
      thumbnailKey: "thumb-1",
    });

    expect(id).toBeTruthy();
    expect(calls[0]!.url).toContain(`/deletion_jobs?documentId=${id}`);
    const fields = JSON.parse(String(calls[0]!.init?.body)).fields;
    expect(fields.targetId.stringValue).toBe("snap-1");
    expect(fields.targetKey.stringValue).toBe("key-1");
    expect(fields.thumbnailKey.stringValue).toBe("thumb-1");
    expect(fields.status.stringValue).toBe("pending");
  });

  it("closes deletion jobs with an update mask", async () => {
    await completeDeletionJob(env, "job-1", 2, true);
    expect(calls[0]!.url).toContain("updateMask.fieldPaths=attempts");
    expect(calls[0]!.url).toContain("updateMask.fieldPaths=status");
    const fields = JSON.parse(String(calls[0]!.init?.body)).fields;
    expect(fields.attempts.integerValue).toBe("2");
    expect(fields.status.stringValue).toBe("failed");
  });

  it("never throws when an audit write fails", async () => {
    fetchMock.mockResolvedValueOnce(jsonResponse({}, false));
    await expect(
      writeAudit(env, {
        actorId: "a",
        action: "x",
        targetType: "t",
        targetId: "1",
      }),
    ).resolves.toBeUndefined();
  });
});

describe("scheduled cleanup", () => {
  it("authenticates Firestore queries with the service account", async () => {
    await handleScheduled({ cron: "*/5 * * * *" } as any, env as any);
    const query = calls.find((c) => c.url.includes(":runQuery"));
    expect(query).toBeDefined();
    expect(new Headers(query?.init?.headers).get("Authorization")).toBe(
      "Bearer svc-token",
    );
  });

  it("queues a retry job instead of marking a failed deletion as deleted", async () => {
    vi.mocked(env.EPHEMERAL_MEDIA.delete).mockRejectedValueOnce(
      new Error("R2 unavailable"),
    );
    await handleScheduled({ cron: "*/5 * * * *" } as any, env as any);

    const jobCall = calls.find((c) => c.url.includes("/deletion_jobs?documentId="));
    expect(jobCall).toBeDefined();
    const jobFields = JSON.parse(String(jobCall?.init?.body)).fields;
    expect(jobFields.targetId.stringValue).toBe("snap-1");
    expect(jobFields.reason.stringValue).toBe("expired");

    const snapPatch = calls.find((c) => c.url.includes("/uniqsnap/snap-1?"));
    expect(snapPatch).toBeDefined();
    const snapFields = JSON.parse(String(snapPatch?.init?.body)).fields;
    expect(snapFields.deletionStatus.stringValue).toBe("pending");
  });
});
