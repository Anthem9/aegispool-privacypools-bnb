# AegisPool — Compliant Shielded Treasury, ERC-5564 Payroll Split, Relay Swaps & Yield Workbench on 0xbow Privacy Pools v2 (BNB Chain)

**HackQuest BNB Privacy Hackathon — Track 2729:** `Privacy Pools — Private Payments, Swaps, and Yield`

> **AegisPool** turns **0xbow Privacy Pools v2** on BNB Chain (Chain ID `56`) into an end-to-end **compliant shielded treasury, private 1×N payroll splitter, gasless atomic relay-swapper, and yield-bearing UTXO workbench**—combining the official `@0xbow/privacy-pools-v2-sdk@1.1.0` TypeScript SDK, Foundry Solidity contracts forked against live BSC Mainnet v2 contracts, and a zero-CDN interactive browser workbench.

---

## 1. Why AegisPool? (Real-World Problem & Solution)

On-chain DAOs, startups, and active BNB Chain treasuries face a painful trilemma:
1. **Transparent treasuries leak alpha & salaries**: Paying contributors, rotating BNB ↔ FDUSD, or parking idle reserves in yield vaults reveals payroll amounts, wallet graphs, and trading intent to every MEV bot and competitor.
2. **Unscreened mixers block institutional adoption**: Exchanges, banks, and compliant counterparties cannot accept funds tainted by illicit flows without cryptographic proof of clean provenance.
3. **Custodial privacy tools risk censorship or lockup**: If a compliance operator goes offline or excludes a deposit, users must still retain unconditional control over their own funds.

**AegisPool** resolves all three on BNB Chain using **0xbow Privacy Pools v2 (ERC-7503 / Association Set Providers)**:
- **Shielded Deposits (`Entrypoint` → `PoolVault`)**: Enforces live BSC Entrypoint rules (`BNB ≥ 0.02`, `FDUSD ≥ 10`, `0 bps` vetting fee), derives BN254 Poseidon UTXO commitments & deterministic `label`s, and inserts them into a Lean Incremental Merkle Tree (LeanIMT, capacity $2^{22} = 4,194,304$ leaves).
- **Private 1×N Payroll Splits (`Transact` + ERC-5564 Stealth + `batch-fee`)**: Splits 1 ASP-approved shielded note into up to 5 unlinkable ERC-5564 stealth addresses using `@0xbow/privacy-pools-v2-sdk/stealth`, anti-cherry-picking per-item fees (`@0xbow/privacy-pools-v2-sdk/batch-fee`), and `EvmPayoutRoutingCodec` calldata—plus an optional **Keystore Viewing Key** audit toggle for CFO/tax selective disclosure.
- **Atomic Private Relay Swaps (`RelaySwaps`)**: Gasless relayed withdrawal routed atomically through BSC Mainnet `RelaySwaps` (`0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8`) with strict `minAmountOut` slippage protection and zero origin-address linkage.
- **Shielded Yield (`ppUSDT` / `PPYieldTokenZap` model)**: Mirrors BSC Privacy Pools v2's production asset routing (where direct USDT is disabled on `Entrypoint` and wrapped into yield-bearing `ppUSDT` shares), allowing idle treasury UTXOs to accrue yield while staying shielded inside the commitment tree.
- **ASP Compliance Innocence Receipts & Non-Custodial Ragequit**: Anchors live `ASPRegistry.latestASPRoot()` + IPFS CID, verifies Poseidon LeanIMT inclusion proofs to issue Zero-Knowledge Compliance Innocence Receipts, and guarantees **100% unconditional Ragequit** back to the original depositor even if an ASP excludes the label.

---

## 2. Live Verified BSC Mainnet 0xbow Privacy Pools v2 Integration

Because `@0xbow/privacy-pools-v2-sdk@1.1.0` ships static `DEPLOYMENTS` only for Sepolia (`11155111`), AegisPool provides a production-verified **BNB Chain Mainnet (Chain ID `56`)** deployment configuration (`sdk/src/bscDeployment.ts`) verified via read-only RPC (`https://bsc-rpc.publicnode.com`) and Foundry Mainnet Fork tests at block **`141,756,663`** ($0 spend, 0 private keys):

| Component | BSC Mainnet Address (`Chain ID 56`) | Live Verified State (Block `141,756,663`) |
|---|---|---|
| **PoolVault** (UUPS Proxy) | `0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed` | Active (`paused=false`), Impl `0x5f89...69c7` (16,710 B), TVL `1.0459 BNB`, `maxStateTreeSize=4,194,304` |
| **Entrypoint** (UUPS Proxy) | `0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3` | Impl `0xce64...39ed` (6,893 B); BNB enabled (`min=0.02 BNB`, `0 bps`); FDUSD enabled (`min=10 FDUSD`, `0 bps`); direct USDT disabled (routed via `ppUSDT`) |
| **ASPRegistry** (UUPS Proxy) | `0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0` | Impl `0x0469...4ec7` (4,664 B); Live `latestASPRoot = 14331924461648...48951`; Live IPFS CID `bafybeicvumcgr546b3atxot5jqkvxubyszwe7ctshrkzfzrgvsge2fzeeu` |
| **Keystore** (UUPS Proxy) | `0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71` | Impl `0x7b91...5f04` (11,383 B); Live `currentRoot = 12358572987155...44946`; `liveness=1200s`; `maxTree=262,144` |
| **AccessRouter** | `0x40a6bC296D87f71Ab31Ca3Bfb50513441fBD5160` | Verified deployed bytecode (1,346 B) |
| **PrivacyPoolRelay** | `0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461` | Verified deployed bytecode (6,697 B) |
| **RelaySwaps** | `0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8` | Verified deployed bytecode (17,152 B) |
| **DepositVerifier** (Wired) | `0x60969D067270ea8538aE83344d941a57e30E11C9` | Wired on live `PoolVault.depositVerifier()` |
| **RagequitVerifier** (Wired) | `0x7c6c7734F1469A5274b8AE4460168e11270559d0` | Wired on live `PoolVault.ragequitVerifier()` |

---

## 3. Privacy Design & Threat Model

| Security Property | Mechanism in AegisPool + Privacy Pools v2 | What Public Observers See | What Authorized Auditors / Users Prove |
|---|---|---|---|
| **Depositor–Recipient Unlinkability** | BN254 Poseidon UTXO commitments (`PoolVault`) + nullifier spend burning | Commitment hashes, nullifier hashes, relayer tx | Zero link between deposit EOA and withdrawal/payroll recipient |
| **Multi-Recipient Payroll Privacy** | `1×N` Transact splits + ERC-5564 one-time stealth addresses (`@0xbow/privacy-pools-v2-sdk/stealth`) | Distinct one-time stealth addresses + 1-byte `viewTag` | Recipients scan with `viewingPrivateKey` and recover exact `stealthPrivateKey` |
| **Compliant Innocence Proofs** | LeanIMT inclusion proof of `label` in live `ASPRegistry.latestASPRoot()` | Only `aspRoot` and opaque `receiptId` | Provenance belongs exclusively to screened clean Association Set |
| **Anti-Censorship / Non-Custodial Exit** | Unconditional `ragequitExit()` bound to original `depositor` | Refund returned solely to original depositor EOA | 100% fund recovery even if ASP excludes the deposit or disappears |
| **Value Conservation & Fee Safety** | On-chain `input == sum(outputs) + relayFee`, `computeBatchFees()`, `minAmountOut` | Reverts on any inflation, double-spend, fee over-cap, or slippage breach | Mathematical solvency and anti-cherry-picking batch relay fee guarantees |

---

## 4. Repository Layout

```text
.
├── src/
│   ├── interfaces/IPrivacyPoolsV2.sol   # ABI-exact live 0xbow v2 BSC interfaces
│   ├── AegisLeanIMT.sol                 # BN254-bounded LeanIMT insertion & proof verifier
│   └── AegisPoolWorkbench.sol           # Core shielded deposit, ASP receipt, 1xN split, relay swap, yield & ragequit
├── test/
│   ├── TestBase.sol                     # Zero-dependency Foundry test base
│   ├── AegisPoolWorkbench.t.sol         # 8 unit & fuzz (128 runs) Solidity tests
│   └── BscMainnetFork.t.sol             # 2 live BSC Mainnet fork tests at block 141,756,663
├── sdk/
│   ├── package.json                     # Official @0xbow/privacy-pools-v2-sdk@1.1.0 + viem
│   ├── src/bscDeployment.ts             # Production BNB Chain (Chain 56) v2 address registry
│   ├── src/aegisEngine.ts               # Poseidon, MerkleService, NoteComputationService, ERC-5564 Stealth, BatchFee, PayoutRouting
│   ├── src/bscLiveTelemetry.ts          # Read-only BSC Mainnet RPC live verifier ($0 spend)
│   └── test/aegispool.test.ts           # 4 end-to-end TypeScript SDK + live BSC RPC tests
├── docs/
│   └── index.html                       # Zero-CDN single-file interactive workbench (GitHub Pages ready)
├── scripts/
│   └── verify_all.sh                    # Runs Foundry + TypeScript SDK + Web Workbench verification
├── TARGET_VERIFICATION.json             # Mode A audit screening + live BSC v2 contract telemetry
├── VERIFICATION_LOG.txt                 # Complete automated verification output log
├── SUBMISSION_GUIDE.md                  # HackQuest Track 2729 form guide, <=230-char X post & 85s storyboard
└── LICENSE                              # MIT License
```

---

## 5. Quickstart & Automated Verification

### Run the Complete Three-Layer Verification Suite
```bash
bash scripts/verify_all.sh
```

### Individual Verification Commands
```bash
# 1. Solidity Unit, Fuzz (128 runs) & Live BSC Mainnet Fork Tests
forge test -vv

# 2. Official @0xbow/privacy-pools-v2-sdk@1.1.0 TypeScript Suite + Live BSC RPC
cd sdk
npm install
npx tsc --noEmit
npm test
npm run verify:rpc

# 3. Launch Zero-CDN Interactive Web Workbench locally
open docs/index.html
```

---

## 6. License

MIT License — see [LICENSE](./LICENSE).
