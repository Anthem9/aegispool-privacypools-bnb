import { randomBytes } from "node:crypto";
import { bytesToHex, getAddress, padHex, toHex, type Address, type Hex } from "viem";
import { privateKeyToAccount } from "viem/accounts";
import {
  BN254_SCALAR_MODULUS,
  CryptoService,
  EvmAddressFieldConverter,
  EvmPayoutRoutingCodec,
  MerkleService,
  NoteComputationService,
  PoseidonHashService,
} from "@0xbow/privacy-pools-v2-sdk";
import {
  CANONICAL_ANNOUNCER_ADDRESS,
  SCHEME_CANONICAL,
  deriveStealthAddress,
  deriveStealthPrivateKey,
  generateEphemeralKeyPair,
  scanAnnouncement,
  type CanonicalMetaAddress,
  type CompressedPubKey,
  type Scalar32,
} from "@0xbow/privacy-pools-v2-sdk/stealth";
import { MAX_BATCH, computeBatchFees } from "@0xbow/privacy-pools-v2-sdk/batch-fee";
import { BSC_PRIVACY_POOLS_V2_DEPLOYMENT } from "./bscDeployment.js";

export interface ShieldedNote {
  ownerAddress: Address;
  tokenAddress: Address;
  valueWei: bigint;
  noteSecret: Hex;
  depositSecret: Hex;
  noteAddressHash: Hex;
  precommitment: Hex;
  label: Hex;
  commitment: Hex;
  nullifier: Hex;
}

export interface StealthRecipientBundle {
  recipientName: string;
  spendingPrivateKey: Scalar32;
  viewingPrivateKey: Scalar32;
  metaAddress: CanonicalMetaAddress;
}

export interface ShieldedPayrollItem {
  recipientName: string;
  amountWei: bigint;
  stealthAddress: Address;
  ephemeralPubKey: string;
  viewTag: number;
  noteCommitment: Hex;
  encodedPayoutRouting: Hex;
}

export interface ASPComplianceProofBundle {
  label: Hex;
  aspRoot: Hex;
  leafIndex: number;
  siblings: Hex[];
  verified: boolean;
  zkInnocenceCertificateHash: Hex;
}

function randomFieldHex(): Hex {
  const raw = (BigInt(bytesToHex(randomBytes(32))) % (BN254_SCALAR_MODULUS - 1n)) + 1n;
  return padHex(toHex(raw), { size: 32 });
}

function toFieldHex(value: bigint): Hex {
  return padHex(toHex(value % BN254_SCALAR_MODULUS), { size: 32 });
}

/**
 * AegisPoolEngine integrates the official `@0xbow/privacy-pools-v2-sdk@1.1.0` cryptographic primitives
 * for BNB Chain (Chain ID 56): Poseidon BN254 hashing, LeanIMT ASP & State proofs,
 * UTXO note commitments & nullifiers, ERC-5564 stealth addresses, batch relay fee calculation,
 * and EVM payout routing calldata encoding.
 */
export class AegisPoolEngine {
  public readonly hashService: PoseidonHashService;
  public readonly cryptoService: CryptoService;
  public readonly merkleService: MerkleService;
  public readonly noteService: NoteComputationService;
  public readonly addressConverter: EvmAddressFieldConverter;
  public readonly payoutCodec: EvmPayoutRoutingCodec;

  private constructor(hashService: PoseidonHashService) {
    this.hashService = hashService;
    this.cryptoService = new CryptoService();
    this.merkleService = new MerkleService({ hashService });
    this.addressConverter = new EvmAddressFieldConverter();
    this.payoutCodec = new EvmPayoutRoutingCodec();
    this.noteService = new NoteComputationService({
      hashService,
      cryptoService: this.cryptoService,
      tokenIdFieldSchema: {
        safeParse: (v: unknown) => ({ success: true as const, data: v as Hex }),
      } as never,
    });
  }

  public static async create(): Promise<AegisPoolEngine> {
    const hashService = await PoseidonHashService.create();
    return new AegisPoolEngine(hashService);
  }

  /**
   * Constructs a complete Privacy Pools v2 shielded UTXO note using official SDK Poseidon circuits:
   * - noteAddressHash = Poseidon(ownerField, noteSecret)
   * - precommitment   = Poseidon(noteAddressHash, tokenField, value, METADATA_STANDARD)
   * - label           = Poseidon(precommitment, depositSecret)
   * - commitment      = Poseidon(precommitment, label)
   * - nullifier       = Poseidon(nullifyingKey, commitment)
   */
  public createShieldedNote(params: {
    ownerAddress: Address;
    tokenAddress?: Address;
    valueWei: bigint;
    privateNullifyingKey?: Hex;
    noteSecret?: Hex;
    depositSecret?: Hex;
  }): ShieldedNote {
    const tokenAddress = params.tokenAddress ?? BSC_PRIVACY_POOLS_V2_DEPLOYMENT.assets.BNB.address;
    const noteSecret = params.noteSecret ?? randomFieldHex();
    const depositSecret = params.depositSecret ?? randomFieldHex();
    const privateNullifyingKey = params.privateNullifyingKey ?? randomFieldHex();

    const ownerField = this.addressConverter.toField(params.ownerAddress);
    const tokenField = this.addressConverter.toField(tokenAddress);
    const valueField = toFieldHex(params.valueWei);

    const noteAddressHash = this.noteService.computeNoteAddressHash(ownerField, noteSecret as never);
    const precommitment = this.noteService.computePrecommitment(
      noteAddressHash,
      tokenField,
      valueField
    );
    const label = this.noteService.computeLabel(precommitment, depositSecret as never);
    const commitment = this.noteService.computeFullCommitment({
      noteAddressHash,
      tokenId: tokenField,
      value: valueField,
      label,
    });
    const nullifier = this.noteService.computeNullifier(privateNullifyingKey as never, commitment);

    return {
      ownerAddress: getAddress(params.ownerAddress),
      tokenAddress: getAddress(tokenAddress),
      valueWei: params.valueWei,
      noteSecret,
      depositSecret,
      noteAddressHash,
      precommitment,
      label,
      commitment,
      nullifier,
    };
  }

  /**
   * Builds a BN254 Poseidon LeanIMT Association Set tree from approved deposit labels,
   * generates an inclusion proof for `targetLabel`, and verifies it cryptographically.
   */
  public async proveASPMembership(
    approvedLabels: Hex[],
    targetLabel: Hex
  ): Promise<ASPComplianceProofBundle> {
    const proof = await this.merkleService.generateMerkleProof(approvedLabels, targetLabel);
    const root = await this.merkleService.computeRoot(approvedLabels);
    const proofValid = await this.merkleService.verifyMerkleProof(proof);
    const verified = proofValid && BigInt(proof.root) === BigInt(root);

    // Deterministic ZK Innocence Certificate digest binding ASP root + target label hash (never reveals recipient)
    const labelHash = this.noteService.computeLabelHash(targetLabel);
    const zkInnocenceCertificateHash = this.hashService.hash([root, labelHash]);

    return {
      label: targetLabel,
      aspRoot: root,
      leafIndex: proof.index,
      siblings: proof.siblings,
      verified,
      zkInnocenceCertificateHash,
    };
  }

  /**
   * Generates a canonical ERC-5564 recipient meta-address (separate spending + viewing secp256k1 keys)
   * using `@0xbow/privacy-pools-v2-sdk/stealth`.
   */
  public createStealthRecipient(recipientName: string): StealthRecipientBundle {
    const spendKp = generateEphemeralKeyPair(SCHEME_CANONICAL);
    const viewKp = generateEphemeralKeyPair(SCHEME_CANONICAL);

    return {
      recipientName,
      spendingPrivateKey: spendKp.privateKey as Scalar32,
      viewingPrivateKey: viewKp.privateKey as Scalar32,
      metaAddress: {
        scheme: SCHEME_CANONICAL,
        spendingPubKey: spendKp.publicKey as CompressedPubKey,
        viewingPubKey: viewKp.publicKey as CompressedPubKey,
      },
    };
  }

  /**
   * Orchestrates a compliant 1xN private payroll / treasury batch using official SDK:
   * - ERC-5564 stealth address derivation (`deriveStealthAddress`)
   * - Recipient-side announcement scanning & stealth private key recovery verification
   * - Standalone anti-cherry-picking batch fee math (`computeBatchFees`)
   * - Canonical EVM `PayoutRouting` calldata encoding (`EvmPayoutRoutingCodec`)
   */
  public buildPrivatePayrollBatch(params: {
    recipients: Array<{ bundle: StealthRecipientBundle; amountWei: bigint }>;
    relayerAddress: Address;
    relayCostWei: bigint;
    feeBps: bigint;
    maxRelayFeeWei: bigint;
    tokenAddress?: Address;
  }): {
    items: ShieldedPayrollItem[];
    perItemFees: bigint[];
    totalFeeWei: bigint;
    totalGrossWei: bigint;
    announcerAddress: Address;
    verifiedRecipientRecoveries: number;
  } {
    if (params.recipients.length === 0 || params.recipients.length > MAX_BATCH) {
      throw new Error(`Batch size must be between 1 and MAX_BATCH (${MAX_BATCH}).`);
    }

    const amountOuts = params.recipients.map((r) => r.amountWei);
    const perItemFees = computeBatchFees({
      relayCost: params.relayCostWei,
      feeBps: params.feeBps,
      flatFee: 0n,
      amountOuts,
      maxRelayFee: params.maxRelayFeeWei,
    });

    const items: ShieldedPayrollItem[] = [];
    let verifiedRecipientRecoveries = 0;

    for (let i = 0; i < params.recipients.length; i++) {
      const { bundle, amountWei } = params.recipients[i];
      const feeAmount = perItemFees[i];

      // 1. Fresh CSPRNG ephemeral keypair per stealth payment (STLTH-13)
      const ephemeral = generateEphemeralKeyPair(SCHEME_CANONICAL);
      const derived = deriveStealthAddress(bundle.metaAddress, ephemeral, SCHEME_CANONICAL);

      // 2. Verify recipient can scan announcement and recover exact signing key for stealthAddress
      const scanned = scanAnnouncement(derived.announcement, {
        scheme: SCHEME_CANONICAL,
        viewingPrivateKey: bundle.viewingPrivateKey,
        spendingPublicKey: bundle.metaAddress.spendingPubKey,
      });
      if (!scanned || getAddress(scanned) !== getAddress(derived.stealthAddress)) {
        throw new Error(`Stealth scan mismatch for ${bundle.recipientName}`);
      }

      const recoveredPriv = deriveStealthPrivateKey(derived.announcement, {
        scheme: SCHEME_CANONICAL,
        viewingPrivateKey: bundle.viewingPrivateKey,
        spendingPrivateKey: bundle.spendingPrivateKey,
      });
      const recoveredAccount = privateKeyToAccount(recoveredPriv as Hex);
      if (getAddress(recoveredAccount.address) !== getAddress(derived.stealthAddress)) {
        throw new Error(`Stealth private key recovery mismatch for ${bundle.recipientName}`);
      }
      verifiedRecipientRecoveries++;

      // 3. Compute child shielded note commitment owned by the stealth address
      const childNote = this.createShieldedNote({
        ownerAddress: getAddress(derived.stealthAddress),
        tokenAddress: params.tokenAddress,
        valueWei: amountWei - feeAmount,
      });

      // 4. Encode official Privacy Pools v2 EVM PayoutRouting calldata
      const encodedPayoutRouting = this.payoutCodec.encode({
        recipient: getAddress(derived.stealthAddress),
        feeRecipient: getAddress(params.relayerAddress),
        feeAmount,
        nativeGas: 0n,
      });

      const decoded = this.payoutCodec.decode(encodedPayoutRouting);
      if (
        getAddress(decoded.recipient) !== getAddress(derived.stealthAddress) ||
        decoded.feeAmount !== feeAmount
      ) {
        throw new Error(`PayoutRouting round-trip mismatch for ${bundle.recipientName}`);
      }

      items.push({
        recipientName: bundle.recipientName,
        amountWei,
        stealthAddress: getAddress(derived.stealthAddress),
        ephemeralPubKey: String(derived.announcement.ephemeralPubKey),
        viewTag: derived.announcement.viewTag,
        noteCommitment: childNote.commitment,
        encodedPayoutRouting,
      });
    }

    const totalFeeWei = perItemFees.reduce((a, b) => a + b, 0n);
    const totalGrossWei = amountOuts.reduce((a, b) => a + b, 0n);

    return {
      items,
      perItemFees,
      totalFeeWei,
      totalGrossWei,
      announcerAddress: getAddress(CANONICAL_ANNOUNCER_ADDRESS),
      verifiedRecipientRecoveries,
    };
  }
}
