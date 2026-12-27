import test from "node:test";
import assert from "node:assert/strict";
import { getAddress, parseEther } from "viem";
import { BN254_SCALAR_MODULUS } from "@0xbow/privacy-pools-v2-sdk";
import { MAX_BATCH } from "@0xbow/privacy-pools-v2-sdk/batch-fee";
import { AegisPoolEngine } from "../src/aegisEngine.js";
import { BSC_PRIVACY_POOLS_V2_DEPLOYMENT } from "../src/bscDeployment.js";
import { fetchBscLiveTelemetry } from "../src/bscLiveTelemetry.js";

test("1. Official 0xbow v2 Poseidon & NoteComputationService produce valid BN254 UTXO notes", async () => {
  const engine = await AegisPoolEngine.create();

  const note = engine.createShieldedNote({
    ownerAddress: "0x1111111111111111111111111111111111111111",
    tokenAddress: BSC_PRIVACY_POOLS_V2_DEPLOYMENT.assets.BNB.address,
    valueWei: parseEther("1.5"),
  });

  assert.ok(BigInt(note.commitment) > 0n && BigInt(note.commitment) < BN254_SCALAR_MODULUS);
  assert.ok(BigInt(note.label) > 0n && BigInt(note.label) < BN254_SCALAR_MODULUS);
  assert.ok(BigInt(note.nullifier) > 0n && BigInt(note.nullifier) < BN254_SCALAR_MODULUS);
  assert.notEqual(note.commitment, note.precommitment);
  assert.notEqual(note.nullifier, note.commitment);
});

test("2. Official 0xbow v2 MerkleService builds & verifies Poseidon LeanIMT ASP inclusion proofs", async () => {
  const engine = await AegisPoolEngine.create();

  const notes = [0.25, 0.5, 1.0, 2.5, 4.0].map((amt, i) =>
    engine.createShieldedNote({
      ownerAddress: getAddress(`0x000000000000000000000000000000000000000${i + 1}`),
      valueWei: parseEther(String(amt)),
    })
  );

  const approvedLabels = notes.map((n) => n.label);
  const bundle = await engine.proveASPMembership(approvedLabels, notes[2].label);

  assert.equal(bundle.verified, true);
  assert.equal(bundle.leafIndex, 2);
  assert.ok(bundle.siblings.length >= 2);
  assert.ok(BigInt(bundle.aspRoot) > 0n && BigInt(bundle.aspRoot) < BN254_SCALAR_MODULUS);
  assert.ok(BigInt(bundle.zkInnocenceCertificateHash) > 0n);

  // Tampering with proof root must fail verification
  const proof = await engine.merkleService.generateMerkleProof(approvedLabels, notes[2].label);
  const fakeRoot = `0x${((BigInt(bundle.aspRoot) + 1n) % BN254_SCALAR_MODULUS).toString(16).padStart(64, "0")}` as `0x${string}`;
  const tamperedValid = await engine.merkleService.verifyMerkleProof({ ...proof, root: fakeRoot });
  assert.equal(tamperedValid, false);
});

test("3. Official 0xbow v2 Stealth (ERC-5564) + BatchFee + EvmPayoutRoutingCodec private payroll split", async () => {
  const engine = await AegisPoolEngine.create();

  const eng1 = engine.createStealthRecipient("Alice (Protocol Engineer)");
  const eng2 = engine.createStealthRecipient("Bob (ZK Researcher)");
  const eng3 = engine.createStealthRecipient("Carol (Security Auditor)");

  const batch = engine.buildPrivatePayrollBatch({
    recipients: [
      { bundle: eng1, amountWei: parseEther("1.2") },
      { bundle: eng2, amountWei: parseEther("0.8") },
      { bundle: eng3, amountWei: parseEther("0.5") },
    ],
    relayerAddress: "0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461",
    relayCostWei: parseEther("0.001"),
    feeBps: 25n, // 0.25%
    maxRelayFeeWei: parseEther("0.05"),
  });

  assert.equal(batch.items.length, 3);
  assert.equal(batch.verifiedRecipientRecoveries, 3);
  assert.equal(batch.totalGrossWei, parseEther("2.5"));
  assert.ok(batch.totalFeeWei > 0n && batch.totalFeeWei < parseEther("0.05"));
  assert.equal(MAX_BATCH, 10);

  // Every stealth address must be unique & unlinkable
  const uniqueAddrs = new Set(batch.items.map((x) => x.stealthAddress));
  assert.equal(uniqueAddrs.size, 3);
});

test("4. Live read-only BSC Mainnet RPC verification of 0xbow Privacy Pools v2 deployment ($0 spend)", async () => {
  const live = await fetchBscLiveTelemetry();

  assert.equal(live.chainId, 56);
  assert.ok(live.blockNumber >= 141_756_663n);
  assert.equal(live.poolVault.paused, false);
  assert.equal(live.poolVault.maxStateTreeSize, 4_194_304n);
  assert.equal(
    getAddress(live.poolVault.aspRegistry),
    getAddress(BSC_PRIVACY_POOLS_V2_DEPLOYMENT.contracts.aspRegistry)
  );
  assert.equal(
    getAddress(live.poolVault.keystore),
    getAddress(BSC_PRIVACY_POOLS_V2_DEPLOYMENT.contracts.keystore)
  );
  assert.ok(live.aspRegistry.latestASPRoot > 0n);
  assert.ok(live.aspRegistry.latestIPFSCIDText.startsWith("bafy"));
  assert.ok(live.keystore.currentRoot > 0n);
  assert.equal(live.entrypoint.bnb.enabled, true);
  assert.equal(live.entrypoint.bnb.minAmount, parseEther("0.02"));
  assert.equal(live.entrypoint.fdusd.enabled, true);
  assert.equal(live.entrypoint.fdusd.minAmount, parseEther("10"));
  assert.ok(live.relaySwapsBytecodeBytes > 10_000);
  assert.ok(live.privacyPoolRelayBytecodeBytes > 5_000);
});
