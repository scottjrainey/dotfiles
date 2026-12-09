#!/usr/bin/env bash
# Behavior tests for the baby-menu cursor-quota server action
# (home/.baby-menu/extensions/cursor-quota/server.ts). Fakes the child-process
# and network boundaries, so no Keychain item or live account is touched and the
# only token involved is a made-up one.
set -u

# shellcheck source=tests/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SERVER="$ROOT/home/.baby-menu/extensions/cursor-quota/server.ts"
TMP_ROOT=$(fm_test_tmproot cursor-quota) || fail "could not create a temp root"
# Resolved before HOME is swapped below: a version-manager shim needs the real one.
NODE=$(node -p process.execPath) || fail "node is not available"

# FAKE_SECURITY_EXIT drives the fake Keychain lookup; 0 returns the fake token.
# FAKE_PRICE_STATUS is the list-price response status. The price is made up.
cat > "$TMP_ROOT/fakes.mjs" <<'EOS'
import childProcess from "node:child_process";
import { syncBuiltinESMExports } from "node:module";
import { promisify } from "node:util";

export const token = `x.${Buffer.from(JSON.stringify({ sub: "fake-user" })).toString("base64url")}.x`;
const exit = Number(process.env.FAKE_SECURITY_EXIT ?? 0);
const execFile = () => { throw new Error("unexpected callback-style execFile"); };
execFile[promisify.custom] = async (file, args) => {
  const expected = "/usr/bin/security find-generic-password -s cursor-access-token -a cursor-user -w";
  if ([file, ...args].join(" ") !== expected) throw new Error("unexpected command");
  if (exit) throw Object.assign(new Error("security failed"), { code: exit });
  return { stdout: `${token}\n`, stderr: "" };
};
childProcess.execFile = execFile;
syncBuiltinESMExports();

globalThis.fetch = async (url, options) => {
  if (String(url) === "https://cursor.com/api/unification/list-price?tier=premium") {
    if (options.headers.Cookie || options.headers.Authorization) throw new Error("credential sent to the public price endpoint");
    const status = Number(process.env.FAKE_PRICE_STATUS ?? 200);
    return Response.json({ tier: "premium", monthly: { amount: { currencyCode: "USD", unitMicros: 12500000 }, taxInclusive: false } }, { status });
  }
  const grok = String(url).endsWith("/get-sand-usage-status");
  const authorized = grok
    ? options.headers.Cookie === `WorkosCursorSessionToken=${encodeURIComponent(`fake-user::${token}`)}`
    : options.headers.Authorization === `Bearer ${token}`;
  if (!authorized) return new Response("{}", { status: 401 });
  if (grok) return Response.json({ usagePercent: 12 });
  if (String(url).endsWith("/GetPlanInfo")) return Response.json({ planInfo: { planName: "Premium" } });
  return Response.json({ billingCycleEnd: "1800000000000", planUsage: { totalPercentUsed: 34 } });
};
EOS

cat > "$TMP_ROOT/run.mjs" <<'EOS'
import { token } from "./fakes.mjs";
const { actions } = await import(process.argv[2]);
const output = JSON.stringify(await actions.getQuota());
if (output.includes(token)) throw new Error("token leaked into the action result");
console.log(output);
EOS

# get_quota <security-exit> [price-status]
get_quota() {
  FAKE_SECURITY_EXIT=$1 FAKE_PRICE_STATUS=${2:-200} HOME="$TMP_ROOT" "$NODE" "$TMP_ROOT/run.mjs" "$SERVER"
}

out=$(get_quota 0) || fail "action failed with a terminal login"
assert_contains "$out" '"ok":true' "terminal login did not produce a snapshot"
assert_contains "$out" '"plan":"Premium"' "plan name missing"
assert_contains "$out" "\"price\":\"\$12.50/mo\"" "list price missing"
assert_contains "$out" '"label":"included usage","percentUsed":34' "plan usage line missing"
assert_contains "$out" '"label":"grok bot usage","percentUsed":12' "grok bot usage line missing"
pass "terminal login yields plan and grok bot usage without the desktop app"

out=$(get_quota 0 500) || fail "action failed without a list price"
assert_contains "$out" '"ok":true' "price failure hid the usage snapshot"
assert_not_contains "$out" '"price"' "price invented when the list price is unavailable"
pass "list price failure leaves the plan unpriced"

out=$(get_quota 44) || fail "action failed when signed out"
assert_contains "$out" '"error":"Grok Build sign-in required"' "missing Keychain item not reported as signed out"
pass "missing Keychain item asks for sign-in"

out=$(get_quota 36) || fail "action failed with a locked Keychain"
assert_contains "$out" '"error":"Grok Build quota unavailable"' "Keychain failure not reported as unavailable"
pass "Keychain failure reports quota unavailable"
