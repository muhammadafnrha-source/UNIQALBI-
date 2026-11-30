// src/services/uniqsnapWindows.ts
// Canonical UniqSnap posting windows. All window boundaries are evaluated in
// the configured IANA timezone (default Asia/Colombo) and never in the
// Worker's UTC runtime timezone.
import type { Env } from "../types";

export const UNIQSNAP_WINDOW_LIMIT = 3;
export const DEFAULT_UNIQSNAP_TIMEZONE = "Asia/Colombo";

export interface UniqSnapWindowDefinition {
  key: "midnight" | "morning" | "lunch" | "evening" | "night";
  label: string;
  /** Inclusive local wall-clock bounds, expressed as seconds since midnight. */
  startSecond: number;
  endSecond: number;
}

export const UNIQSNAP_WINDOWS: readonly UniqSnapWindowDefinition[] = [
  { key: "midnight", label: "🌌 Midnight", startSecond: 0, endSecond: 4 * 3600 + 59 * 60 + 59 },
  { key: "morning", label: "🌅 Morning", startSecond: 5 * 3600, endSecond: 12 * 3600 - 1 },
  { key: "lunch", label: "☀️ Lunch / Afternoon", startSecond: 12 * 3600, endSecond: 16 * 3600 - 1 },
  { key: "evening", label: "🌇 Evening", startSecond: 16 * 3600, endSecond: 19 * 3600 - 1 },
  { key: "night", label: "🌙 Night", startSecond: 19 * 3600, endSecond: 24 * 3600 - 1 },
];

export interface ResolvedUniqSnapWindow {
  key: UniqSnapWindowDefinition["key"];
  label: string;
  /** Local calendar date in YYYY-MM-DD (midnight belongs to that same day). */
  windowDate: string;
  /** UTC instants for the inclusive local window bounds. */
  windowStartAt: string;
  windowEndAt: string;
  serverNow: string;
  timezone: string;
}

interface ZonedParts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
}

/** Environment type is intentionally untouched; the var is optional at runtime. */
export function getUniqSnapTimezone(env: Env): string {
  const configured = (env as Env & { UNIQSNAP_TIMEZONE?: string }).UNIQSNAP_TIMEZONE;
  return safeTimeZone(configured && configured.trim() ? configured.trim() : DEFAULT_UNIQSNAP_TIMEZONE);
}

function safeTimeZone(timeZone: string): string {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone });
    return timeZone;
  } catch {
    return DEFAULT_UNIQSNAP_TIMEZONE;
  }
}

function partsInZone(date: Date, timeZone: string): ZonedParts {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const value = (type: Intl.DateTimeFormatPartTypes) =>
    Number(parts.find((part) => part.type === type)?.value ?? 0);
  return {
    year: value("year"),
    month: value("month"),
    day: value("day"),
    hour: value("hour"),
    minute: value("minute"),
    second: value("second"),
  };
}

function pad(value: number): string {
  return String(value).padStart(2, "0");
}

/**
 * Convert a local wall-clock value in `timeZone` to a UTC instant. Two passes
 * are used so the offset is correct even around daylight-saving transitions.
 */
function zonedInstant(
  year: number,
  month: number,
  day: number,
  hour: number,
  minute: number,
  second: number,
  timeZone: string,
): Date {
  const wallAsUtc = Date.UTC(year, month - 1, day, hour, minute, second);
  const firstGuessOffset = () => {
    const p = partsInZone(new Date(wallAsUtc), timeZone);
    return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - wallAsUtc;
  };
  let instant = wallAsUtc - firstGuessOffset();
  const refined = partsInZone(new Date(instant), timeZone);
  const refinedAsUtc = Date.UTC(
    refined.year,
    refined.month - 1,
    refined.day,
    refined.hour,
    refined.minute,
    refined.second,
  );
  instant += wallAsUtc - refinedAsUtc;
  return new Date(instant);
}

function secondsToClock(seconds: number): { hour: number; minute: number; second: number } {
  return {
    hour: Math.floor(seconds / 3600),
    minute: Math.floor((seconds % 3600) / 60),
    second: seconds % 60,
  };
}

/** Resolve the active posting window for an instant in the configured zone. */
export function resolveUniqSnapWindow(now: Date, timeZone: string): ResolvedUniqSnapWindow {
  const zone = safeTimeZone(timeZone);
  const local = partsInZone(now, zone);
  const secondOfDay = local.hour * 3600 + local.minute * 60 + local.second;
  const window = UNIQSNAP_WINDOWS.find(
    (candidate) => secondOfDay >= candidate.startSecond && secondOfDay <= candidate.endSecond,
  ) ?? UNIQSNAP_WINDOWS[0]!;
  const windowDate = `${local.year}-${pad(local.month)}-${pad(local.day)}`;
  const start = secondsToClock(window.startSecond);
  const end = secondsToClock(window.endSecond);
  const windowStartAt = zonedInstant(
    local.year,
    local.month,
    local.day,
    start.hour,
    start.minute,
    start.second,
    zone,
  ).toISOString();
  const windowEndAt = zonedInstant(
    local.year,
    local.month,
    local.day,
    end.hour,
    end.minute,
    end.second,
    zone,
  ).toISOString();

  return {
    key: window.key,
    label: window.label,
    windowDate,
    windowStartAt,
    windowEndAt,
    serverNow: now.toISOString(),
    timezone: zone,
  };
}
