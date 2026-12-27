import { createPublicClient, formatEther, hexToString, http, parseAbi } from "viem";
import { bsc } from "viem/chains";
import { BSC_PRIVACY_POOLS_V2_DEPLOYMENT, BSC_PUBLIC_RPC } from "./bscDeployment.js";

const POOL_VAULT_ABI = parseAbi([
  "function aspRegistry() view returns (address)",
  "function keystore() view returns (address)",
  "function depositVerifier() view returns (address)",
  "function ragequitVerifier() view returns (address)",
  "function maxStateTreeSize() view returns (uint256)",
  "function paused() view returns (bool)",
]);

const ASP_REGISTRY_ABI = parseAbi([
  "function latestASPRoot() view returns (uint256)",
  "function latestIPFSCID() view returns (bytes)",
]);

const KEYSTORE_ABI = parseAbi([
  "function currentRoot() view returns (uint256)",
  "function keystoreRootLiveness() view returns (uint256)",
  "function maxKeystoreTreeSize() view returns (uint256)",
]);

const ENTRYPOINT_ABI = parseAbi([
  "function poolVault() view returns (address)",
  "function assets(address) view returns (bool enabled, uint256 minAmount, uint256 vettingFeeBPS, uint256 maxRelayFee)",
]);

export interface BscLiveTelemetryReport {
  chainId: number;
  rpcUrl: string;
  blockNumber: bigint;
  poolVault: {
    address: string;
    paused: boolean;
    maxStateTreeSize: bigint;
    bnbBalanceWei: bigint;
    bnbBalanceFormatted: string;
    aspRegistry: string;
    keystore: string;
    depositVerifier: string;
    ragequitVerifier: string;
  };
  aspRegistry: {
    address: string;
    latestASPRoot: bigint;
    latestIPFSCIDHex: string;
    latestIPFSCIDText: string;
  };
  keystore: {
    address: string;
    currentRoot: bigint;
    keystoreRootLivenessSeconds: bigint;
    maxKeystoreTreeSize: bigint;
  };
  entrypoint: {
    address: string;
    poolVault: string;
    bnb: { enabled: boolean; minAmount: bigint; vettingFeeBPS: bigint; maxRelayFee: bigint };
    fdusd: { enabled: boolean; minAmount: bigint; vettingFeeBPS: bigint; maxRelayFee: bigint };
    usdtDirect: { enabled: boolean; minAmount: bigint; vettingFeeBPS: bigint; maxRelayFee: bigint };
  };
  relaySwapsBytecodeBytes: number;
  privacyPoolRelayBytecodeBytes: number;
}

export async function fetchBscLiveTelemetry(rpcUrl: string = BSC_PUBLIC_RPC): Promise<BscLiveTelemetryReport> {
  const client = createPublicClient({
    chain: bsc,
    transport: http(rpcUrl, { timeout: 15_000 }),
  });

  const c = BSC_PRIVACY_POOLS_V2_DEPLOYMENT.contracts;
  const a = BSC_PRIVACY_POOLS_V2_DEPLOYMENT.assets;

  const [
    blockNumber,
    vaultPaused,
    maxStateTreeSize,
    vaultBnbBalance,
    wiredAsp,
    wiredKeystore,
    wiredDepositVerifier,
    wiredRagequitVerifier,
    latestASPRoot,
    latestIPFSCIDHex,
    ksRoot,
    ksLiveness,
    ksMaxSize,
    entryVault,
    bnbCfg,
    fdusdCfg,
    usdtCfg,
    relaySwapsCode,
    relayCode,
  ] = await Promise.all([
    client.getBlockNumber(),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "paused" }),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "maxStateTreeSize" }),
    client.getBalance({ address: c.poolVault }),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "aspRegistry" }),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "keystore" }),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "depositVerifier" }),
    client.readContract({ address: c.poolVault, abi: POOL_VAULT_ABI, functionName: "ragequitVerifier" }),
    client.readContract({ address: c.aspRegistry, abi: ASP_REGISTRY_ABI, functionName: "latestASPRoot" }),
    client.readContract({ address: c.aspRegistry, abi: ASP_REGISTRY_ABI, functionName: "latestIPFSCID" }),
    client.readContract({ address: c.keystore, abi: KEYSTORE_ABI, functionName: "currentRoot" }),
    client.readContract({ address: c.keystore, abi: KEYSTORE_ABI, functionName: "keystoreRootLiveness" }),
    client.readContract({ address: c.keystore, abi: KEYSTORE_ABI, functionName: "maxKeystoreTreeSize" }),
    client.readContract({ address: c.entrypoint, abi: ENTRYPOINT_ABI, functionName: "poolVault" }),
    client.readContract({ address: c.entrypoint, abi: ENTRYPOINT_ABI, functionName: "assets", args: [a.BNB.address] }),
    client.readContract({ address: c.entrypoint, abi: ENTRYPOINT_ABI, functionName: "assets", args: [a.FDUSD.address] }),
    client.readContract({ address: c.entrypoint, abi: ENTRYPOINT_ABI, functionName: "assets", args: [a.USDT.address] }),
    client.getCode({ address: c.relaySwaps }),
    client.getCode({ address: c.privacyPoolRelay }),
  ]);

  const latestIPFSCIDText = hexToString(latestIPFSCIDHex);

  return {
    chainId: 56,
    rpcUrl,
    blockNumber,
    poolVault: {
      address: c.poolVault,
      paused: vaultPaused,
      maxStateTreeSize,
      bnbBalanceWei: vaultBnbBalance,
      bnbBalanceFormatted: `${formatEther(vaultBnbBalance)} BNB`,
      aspRegistry: wiredAsp,
      keystore: wiredKeystore,
      depositVerifier: wiredDepositVerifier,
      ragequitVerifier: wiredRagequitVerifier,
    },
    aspRegistry: {
      address: c.aspRegistry,
      latestASPRoot,
      latestIPFSCIDHex,
      latestIPFSCIDText,
    },
    keystore: {
      address: c.keystore,
      currentRoot: ksRoot,
      keystoreRootLivenessSeconds: ksLiveness,
      maxKeystoreTreeSize: ksMaxSize,
    },
    entrypoint: {
      address: c.entrypoint,
      poolVault: entryVault,
      bnb: { enabled: bnbCfg[0], minAmount: bnbCfg[1], vettingFeeBPS: bnbCfg[2], maxRelayFee: bnbCfg[3] },
      fdusd: { enabled: fdusdCfg[0], minAmount: fdusdCfg[1], vettingFeeBPS: fdusdCfg[2], maxRelayFee: fdusdCfg[3] },
      usdtDirect: { enabled: usdtCfg[0], minAmount: usdtCfg[1], vettingFeeBPS: usdtCfg[2], maxRelayFee: usdtCfg[3] },
    },
    relaySwapsBytecodeBytes: relaySwapsCode ? (relaySwapsCode.length - 2) / 2 : 0,
    privacyPoolRelayBytecodeBytes: relayCode ? (relayCode.length - 2) / 2 : 0,
  };
}

// CLI entrypoint
if (import.meta.url === `file://${process.argv[1]}`) {
  fetchBscLiveTelemetry()
    .then((report) => {
      console.log(
        JSON.stringify(
          report,
          (_k, v) => (typeof v === "bigint" ? v.toString() : v),
          2
        )
      );
    })
    .catch((err) => {
      console.error("Failed to fetch BSC Privacy Pools v2 telemetry:", err);
      process.exit(1);
    });
}
