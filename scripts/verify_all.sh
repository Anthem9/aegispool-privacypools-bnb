#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.foundry/bin:$PATH"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "================================================================"
echo "AegisPool Full-Stack Verification Suite (Zero Spend / Zero Keys)"
echo "Timestamp (UTC): $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "================================================================"

echo ""
echo "[1/4] Foundry Solidity Unit, Fuzz (128 runs) & Live BSC Mainnet Fork Tests"
forge test -vv

echo ""
echo "[2/4] TypeScript Strict Typecheck (sdk/tsconfig.json)"
(cd sdk && npx tsc --noEmit)

echo ""
echo "[3/4] Official @0xbow/privacy-pools-v2-sdk@1.1.0 Cryptographic + Live BSC Mainnet RPC Tests"
(cd sdk && npm test)

echo ""
echo "[4/4] Zero-CDN Interactive Web Workbench Verification (docs/index.html)"
node -e '
const fs = require("node:fs");
const vm = require("node:vm");
const html = fs.readFileSync("docs/index.html", "utf8");
const externalAssets = html.match(/<(script|link)[^>]+(src|href)="https?:\/\//gi) || [];
if (externalAssets.length > 0) {
  throw new Error("External CDN assets detected: " + externalAssets.join(", "));
}
const scriptMatch = html.match(/<script>([\s\S]*?)<\/script>/);
if (!scriptMatch) throw new Error("Missing inline <script> block");
new vm.Script(scriptMatch[1]);
const requiredTabs = ["tab-deposit", "tab-payroll", "tab-swap", "tab-yield", "tab-asp"];
for (const id of requiredTabs) {
  if (!html.includes(`id="${id}"`)) throw new Error("Missing tab: " + id);
}
const xPost = "Built AegisPool on @0xbowio Privacy Pools v2 for #BNBPrivacyHackathon: live BSC Mainnet ASP sync, 1xN ERC-5564 stealth payroll splits, atomic RelaySwaps, ppUSDT shielded yield & non-custodial Ragequit. #BNBChain";
if (xPost.length > 230) throw new Error("X post exceeds 230 chars: " + xPost.length);
console.log(`PASS: docs/index.html zero-CDN verified (${html.length} bytes, 0 external links, valid JS syntax, all 5 tabs present, X post = ${xPost.length}/230 chars).`);
'

echo ""
echo "================================================================"
echo "ALL 4 VERIFICATION LAYERS PASSED (100% GREEN)"
echo "================================================================"
