import { execFile } from "node:child_process";
import { promisify } from "node:util";
const execFileAsync = promisify(execFile);
type Snapshot = { plan?: string; price?: string; windows: Array<{ id: string; label: string; percentUsed: number; resetAt?: string }>; refreshedAt: string; stale: boolean };
let lastGood: Snapshot | undefined;
const clamp = (value: number) => Math.max(0, Math.min(100, value));
const toIsoDate = (value: unknown) => {
  const date = new Date(typeof value === "number" ? value : String(value));
  return Number.isNaN(date.valueOf()) ? undefined : date.toISOString();
};
// The token is the cursor-agent terminal login. cursor-agent stores it in the macOS Keychain through
// /usr/bin/security, which puts that tool on the item's access list, so reading it the same way does not prompt.
// The token must stay out of argv, logs and error messages.
async function readToken() {
  try {
    const { stdout } = await execFileAsync("/usr/bin/security", ["find-generic-password", "-s", "cursor-access-token", "-a", "cursor-user", "-w"], { timeout: 5_000 });
    return stdout.trim() || undefined;
  } catch (error) {
    if ((error as { code?: unknown }).code === 44) return undefined; // errSecItemNotFound: signed out
    throw error;
  }
}
async function getGrokbotWindow(token: string) {
  const payload = token.split(".")[1];
  if (!payload) return undefined;
  let subject: unknown;
  try { subject = JSON.parse(Buffer.from(payload, "base64url").toString("utf8")).sub; } catch { return undefined; }
  if (typeof subject !== "string" || !subject) return undefined;
  const response = await fetch("https://cursor.com/api/dashboard/get-sand-usage-status", {
    method: "POST",
    headers: {
      Cookie: `WorkosCursorSessionToken=${encodeURIComponent(`${subject}::${token}`)}`,
      Origin: "https://cursor.com",
      Accept: "application/json",
      "content-type": "application/json",
    },
    body: "{}",
    signal: AbortSignal.timeout(15_000),
  });
  if (!response.ok) return undefined;
  const usage = await response.json() as { usagePercent?: unknown; nextResetTimestampUtc?: unknown };
  return typeof usage.usagePercent === "number" && Number.isFinite(usage.usagePercent)
    ? { id: "grokbot_usage", label: "grok bot usage", percentUsed: clamp(usage.usagePercent), resetAt: toIsoDate(usage.nextResetTimestampUtc) }
    : undefined;
}
// GetPlanInfo returns an empty price for the Premium plan. This is the list price (before tax) that the Cursor
// dashboard itself shows. The endpoint is public, so no credential is sent to it.
async function getListPrice(plan: unknown) {
  if (typeof plan !== "string" || plan.toLowerCase() !== "premium") return undefined;
  const response = await fetch("https://cursor.com/api/unification/list-price?tier=premium", { headers: { Accept: "application/json" }, signal: AbortSignal.timeout(15_000) });
  if (!response.ok) return undefined;
  const { monthly } = await response.json() as { monthly?: { amount?: { currencyCode?: unknown; unitMicros?: unknown } } };
  const { currencyCode, unitMicros } = monthly?.amount ?? {};
  if (typeof currencyCode !== "string" || typeof unitMicros !== "number" || !(unitMicros > 0)) return undefined;
  const amount = unitMicros / 1_000_000;
  const digits = Number.isInteger(amount) ? 0 : 2;
  return `${new Intl.NumberFormat("en-US", { style: "currency", currency: currencyCode, minimumFractionDigits: digits, maximumFractionDigits: digits }).format(amount)}/mo`;
}
export const actions = { async getQuota() {
  let token: string | undefined; try { token = await readToken(); } catch { return lastGood ? { ok: true, data: { ...lastGood, stale: true } } : { ok: false, error: "Grok Build quota unavailable", sourceTried: ["keychain"] }; }
  if (!token) return { ok: false, error: "Grok Build sign-in required", sourceTried: ["keychain"] };
  try {
    const headers = { Authorization: `Bearer ${token}`, "content-type": "application/json", "connect-protocol-version": "1" };
    const usageResponse = await fetch("https://api2.cursor.sh/aiserver.v1.DashboardService/GetCurrentPeriodUsage", { method: "POST", headers, body: "{}", signal: AbortSignal.timeout(15_000) });
    if (!usageResponse.ok) return lastGood ? { ok: true, data: { ...lastGood, stale: true } } : { ok: false, error: usageResponse.status === 401 || usageResponse.status === 403 ? "Grok Build sign-in required" : "Grok Build quota unavailable", sourceTried: ["api"] };
    const usage = await usageResponse.json() as any; const planResponse = await fetch("https://api2.cursor.sh/aiserver.v1.DashboardService/GetPlanInfo", { method: "POST", headers, body: "{}", signal: AbortSignal.timeout(15_000) }).catch(() => undefined); const planBody = planResponse?.ok ? await planResponse.json() as any : undefined;
    const resetAt = toIsoDate(Number(usage.billingCycleEnd));
    const windows = [["totalPercentUsed", "included usage", "included_usage"], ["autoPercentUsed", "auto usage", "auto_usage"], ["apiPercentUsed", "api usage", "api_usage"]].flatMap(([key, label, id]) => { const value = usage.planUsage?.[key]; return typeof value === "number" && Number.isFinite(value) ? [{ id, label, percentUsed: clamp(value), resetAt }] : []; });
    const grokbotWindow = await getGrokbotWindow(token).catch(() => undefined); if (grokbotWindow) windows.push(grokbotWindow);
    if (!windows.length) throw new Error("No quota windows");
    const plan = planBody?.planInfo?.planName; const price = await getListPrice(plan).catch(() => undefined);
    lastGood = { plan, price, windows, refreshedAt: new Date().toISOString(), stale: false }; return { ok: true, data: lastGood };
  } catch { return lastGood ? { ok: true, data: { ...lastGood, stale: true } } : { ok: false, error: "Grok Build quota unavailable", sourceTried: ["api"] }; }
} };
