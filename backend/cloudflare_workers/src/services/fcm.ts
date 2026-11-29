// src/services/fcm.ts
import type { Env } from "../types";
import { getGoogleAccessToken, SCOPES } from "./googleAuth";

export interface FcmMessage {
  token?: string;
  topic?: string;
  title: string;
  body: string;
  data?: Record<string, string>;
  imageUrl?: string;
}

export async function sendFcm(env: Env, msg: FcmMessage): Promise<{ success: boolean; messageId?: string; error?: string }> {
  const accessToken = await getGoogleAccessToken(env, SCOPES.fcm);
  const projectId = env.FIREBASE_PROJECT_ID;
  const notification: Record<string, unknown> = { title: msg.title, body: msg.body };
  if (msg.imageUrl) notification.image = msg.imageUrl;
  const message: Record<string, unknown> = { notification };
  if (msg.data) message.data = msg.data;
  if (msg.token) message.token = msg.token;
  else if (msg.topic) message.topic = msg.topic;

  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`, {
    method: "POST",
    headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
    body: JSON.stringify({ message }),
  });
  const data = (await res.json()) as { name?: string; error?: { message?: string } };
  if (!res.ok) return { success: false, error: data.error?.message ?? `HTTP ${res.status}` };
  return data.name
    ? { success: true, messageId: data.name }
    : { success: true };
}

const FS = (env: Env) => `https://firestore.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;

export async function sendFcmToUser(env: Env, userId: string, msg: Omit<FcmMessage, "token">): Promise<void> {
  // Server-side lookup with service-account credentials (client rules deny reading other users).
  const token = await getGoogleAccessToken(env, SCOPES.datastore);
  const res = await fetch(`${FS(env)}/users/${userId}`, { headers: { Authorization: `Bearer ${token}` } });
  if (!res.ok) return;
  const doc = (await res.json()) as { fields?: { fcmTokens?: { arrayValue?: { values?: { stringValue?: string }[] } } } };
  const tokens = (doc.fields?.fcmTokens?.arrayValue?.values ?? []).map((v) => v.stringValue).filter(Boolean) as string[];
  await Promise.all(tokens.map((t) => sendFcm(env, { ...msg, token: t })));
}
