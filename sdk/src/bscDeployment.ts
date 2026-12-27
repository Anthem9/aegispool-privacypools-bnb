import type { Address } from "viem";
import { DEPLOYMENTS } from "@0xbow/privacy-pools-v2-sdk";

/**
 * Production 0xbow Privacy Pools v2 Deployment Configuration for BNB Chain Mainnet (Chain ID 56).
 *
 * Note: `@0xbow/privacy-pools-v2-sdk@1.1.0` ships static `DEPLOYMENTS` only for Sepolia (11155111).
 * AegisPool supplies the live deterministic BNB Chain Mainnet (Chain ID 56) deployment verified
 * via read-only RPC at BSC Mainnet block 141,756,663.
 */
export const BSC_CHAIN_ID = 56 as const;
export const BSC_PUBLIC_RPC = "https://bsc-rpc.publicnode.com" as const;

export const BSC_PRIVACY_POOLS_V2_DEPLOYMENT = {
  chainId: BSC_CHAIN_ID,
  networkName: "BNB Smart Chain Mainnet",
  rpcUrl: BSC_PUBLIC_RPC,
  aspEndpoint: "https://api-v2.0xbow.io",
  contracts: {
    poolVault: "0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed" as Address,
    poolVaultImplementation: "0x5f89cd5c3610c2ad870b1b33126d209fecdb69c7" as Address,
    entrypoint: "0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3" as Address,
    entrypointImplementation: "0xce641ed02c54b074be5d04ce345d1cedeaaf39ed" as Address,
    keystore: "0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71" as Address,
    keystoreImplementation: "0x7b915008ffa267271e9e328430fe328ea02c5f04" as Address,
    aspRegistry: "0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0" as Address,
    aspRegistryImplementation: "0x046991310b099e86af239d3a4f3ab3e196f24ec7" as Address,
    accessRouter: "0x40a6bC296D87f71Ab31Ca3Bfb50513441fBD5160" as Address,
    privacyPoolRelay: "0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461" as Address,
    relaySwaps: "0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8" as Address,
    depositVerifier: "0x60969D067270ea8538aE83344d941a57e30E11C9" as Address,
    ragequitVerifier: "0x7c6c7734F1469A5274b8AE4460168e11270559d0" as Address,
    erc5564Announcer: "0x55649E01B5Df198D18D95b5cc5051630cfD45564" as Address,
  },
  assets: {
    BNB: {
      symbol: "BNB",
      address: "0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE" as Address,
      decimals: 18,
      minDepositWei: 20_000_000_000_000_000n, // 0.02 BNB (verified live on BSC Entrypoint)
      vettingFeeBps: 0n,
    },
    FDUSD: {
      symbol: "FDUSD",
      address: "0xc5f0f7b66764F6ec8C8Dff7BA683102295E16409" as Address,
      decimals: 18,
      minDepositWei: 10_000_000_000_000_000_000n, // 10 FDUSD (verified live on BSC Entrypoint)
      vettingFeeBps: 0n,
    },
    USDT: {
      symbol: "USDT",
      address: "0x55d398326f99059fF775485246999027B3197955" as Address,
      decimals: 18,
      note: "Routed through yield-bearing ppUSDT (PPYieldTokenZap) on BSC Privacy Pools v2",
    },
  },
  sdkBundledDeploymentChains: Object.keys(DEPLOYMENTS),
} as const;
