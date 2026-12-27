# AegisPool — HackQuest BNB Privacy Hackathon Submission Guide

## 1. Exact Target Metadata

- **Hackathon:** BNB Privacy Hackathon (HackQuest)
- **Hackathon URL:** `https://www.hackquest.io/hackathons/BNB-Privacy-Hackathon`
- **Track ID:** `2729`
- **Exact Track Name:** `Privacy Pools — Private Payments, Swaps, and Yield`
- **Prize Pool:** `$2,500 USD`
- **Submission Deadline:** `2027-01-15T23:59:00Z`
- **Project Name:** `AegisPool`
- **One-Line Tagline:** `Compliant shielded treasury, 1×N ERC-5564 private payroll splitter, atomic RelaySwaps & ppUSDT yield workbench powered by 0xbow Privacy Pools v2 on BNB Chain.`

---

## 2. Four Required HackQuest Submission Links (Coordinator Publish Checklist)

1. **Project codebase (GitHub Repo):** `https://github.com/<your-handle>/aegispool-bsc` *(Push local `main` branch to a new public GitHub repository)*
2. **App website (GitHub Pages):** `https://<your-handle>.github.io/aegispool-bsc/` *(Enable GitHub Pages from `main` → `/docs` — `docs/index.html` is zero-CDN and ready immediately)*
3. **X post introducing the product:** Post the verified ≤230-character copy in Section 3 below and paste the tweet URL
4. **Video pitch (85 seconds):** Record screen walkthrough following the storyboard in Section 4, upload to YouTube/Loom, and paste the public URL

---

## 3. Ready-to-Post X (Twitter) Copy (211 Characters — Verified ≤ 230 Chars)

```text
Built AegisPool on @0xbowio Privacy Pools v2 for #BNBPrivacyHackathon: live BSC Mainnet ASP sync, 1xN ERC-5564 stealth payroll splits, atomic RelaySwaps, ppUSDT shielded yield & non-custodial Ragequit. #BNBChain
```

*(Character count: **211 characters** — fits cleanly under the 230-character limit with room for your GitHub/Pages URL if shortened or replied in thread.)*

---

## 4. 85-Second Demo Video Storyboard

| Time | Scene / Screen | Narration & Key Proof Point |
|---|---|---|
| **0:00 – 0:12** | `docs/index.html` Hero + Telemetry Bar | Introduce **AegisPool** for Track 2729 (`Privacy Pools — Private Payments, Swaps, and Yield`). Click **"Refresh Live BSC RPC"** to show live BNB Chain Mainnet block, `PoolVault` TVL (`1.0459 BNB`), `ASPRegistry` root, and decoded IPFS CID `bafybeicv...2fzeeu`. |
| **0:12 – 0:28** | Tab 1: Shielded Deposit & LeanIMT | Attempt a `0.01 BNB` deposit (reverts against live Entrypoint `0.02 BNB` minimum), then shield `1.25 BNB`. Point out the BN254 commitment, deterministic ASP `label`, and live LeanIMT tree visual updating instantly. |
| **0:28 – 0:46** | Tab 2: 1×N ERC-5564 Stealth Payroll Split | Select an ASP-approved note, split `45% / 35% / 20%` across Alice, Bob, and Carol with `@0xbow/privacy-pools-v2-sdk/batch-fee` standalone fees. Toggle **Public Chain Observer vs. Auditor (Viewing Key)** to prove selective disclosure without leaking payroll on-chain. |
| **0:46 – 0:58** | Tab 3 & Tab 4: Atomic Relay Swap & Shielded `ppUSDT` Yield | Run a gasless `RelaySwaps` (`0xd039...60a8`) BNB → FDUSD swap with `minAmountOut` slippage guard, then slide the `ppUSDT` shielded yield horizon to show yield compounding privately inside UTXO commitments. |
| **0:58 – 1:12** | Tab 5: ASP Compliance Receipt & Non-Custodial Ragequit | Issue a **ZK Compliance Innocence Receipt** for an approved note. Then click **Toggle ASP Inclusion (Simulate Exclusion)** and execute **Non-Custodial Ragequit**, proving 100% unconditional depositor fund recovery even under ASP censorship. |
| **1:12 – 1:25** | Terminal: `bash scripts/verify_all.sh` | Show all **10/10 Foundry tests** (including 128 fuzz runs + 2 live BSC Mainnet Fork tests) and **4/4 official `@0xbow/privacy-pools-v2-sdk@1.1.0` TypeScript tests** passing in green at `$0` spend. Close on GitHub + live workbench URL. |

---

## 5. Rubric Alignment Summary (Track 2729)

- **Real-world usefulness (30%):** Solves DAO/startup shielded payroll, private treasury swaps, compliant exchange off-ramping (ZK Innocence Receipts), and idle-reserve `ppUSDT` yield on BNB Chain.
- **Use of v2 features (25%):** Directly integrates `@0xbow/privacy-pools-v2-sdk@1.1.0` (`PoseidonHashService`, `MerkleService`, `NoteComputationService`, `/stealth` ERC-5564 derivation/scanning/key-recovery, `/batch-fee`, `EvmPayoutRoutingCodec`) + live BSC Mainnet v2 contracts (`PoolVault`, `Entrypoint`, `ASPRegistry`, `Keystore`, `RelaySwaps`, `PrivacyPoolRelay`).
- **User experience (20%):** Zero-CDN, offline-capable + live-RPC interactive workbench (`docs/index.html`) covering all 5 core flows with instant LeanIMT visualization and Auditor/Public toggle.
- **Privacy design (15%):** Explicit threat model separating what is hidden (origin-to-recipient graph, payroll splits, swap origin, yield holder identity) from what is provable (ASP set membership, conservation of value, Ragequit non-custodial exit).
- **Technical execution (10%):** 14 automated tests passing across Solidity (Foundry unit + 128-run fuzz + live BSC Mainnet fork) and TypeScript (official 0xbow v2 SDK + live BSC Mainnet RPC), plus zero-CDN web validation.
