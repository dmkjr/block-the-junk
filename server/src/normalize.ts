const EMAIL_MAX = 254;

/** Returns the normalized address for the kind, or null when invalid. */
export function normalizeAddress(kind: string, raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const s = raw.trim();
  if (!s || s.length > 320) return null;
  if (kind === "email") return normalizeEmail(s);
  if (kind === "call" || kind === "text") return normalizePhone(s);
  return null;
}

/** Normalizes a lookup address of unknown kind (phone or email). */
export function normalizeAny(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  return raw.includes("@") ? normalizeAddress("email", raw) : normalizeAddress("call", raw);
}

export function normalizeEmail(s: string): string | null {
  const e = s.trim().toLowerCase();
  if (e.length > EMAIL_MAX || /\s/.test(e)) return null;
  const parts = e.split("@");
  if (parts.length !== 2) return null;
  const [local, domain] = parts;
  if (!local || !domain || !domain.includes(".")) return null;
  if (domain.startsWith(".") || domain.endsWith(".") || domain.includes("..")) return null;
  return e;
}

export function normalizePhone(s: string): string | null {
  // Only digits, spaces and common phone punctuation are allowed.
  if (!/^[+\d\s().\-]+$/.test(s)) return null;
  const digits = s.replace(/\D/g, "");
  if (digits.length === 10) return "+1" + digits;
  if (digits.length === 11 && digits.startsWith("1")) return "+" + digits;
  if (/^\d{5,6}$/.test(digits) && !s.includes("+")) return digits;
  return null;
}

export const UUID_V4 = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
export const isUuidV4 = (v: unknown): v is string => typeof v === "string" && UUID_V4.test(v);
