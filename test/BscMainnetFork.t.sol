// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {TestBase} from "test/TestBase.sol";
import {AegisPoolWorkbench} from "src/AegisPoolWorkbench.sol";
import {AegisLeanIMT} from "src/AegisLeanIMT.sol";
import {IASPRegistryV2, IEntrypointV2, IKeystoreV2, IPoolVaultV2} from "src/interfaces/IPrivacyPoolsV2.sol";

/// @title BscMainnetForkTest
/// @notice Forks live BNB Chain Mainnet (Chain ID 56) via read-only public RPC ($0 spend, 0 private keys)
///         to prove live wiring against the real production 0xbow Privacy Pools v2 deployment.
contract BscMainnetForkTest is TestBase {
    string internal constant BSC_RPC = "https://bsc-rpc.publicnode.com";
    uint256 internal constant PINNED_BLOCK = 141756663;

    // Live 0xbow Privacy Pools v2 Production Addresses on BNB Chain Mainnet (Chain ID 56)
    address internal constant BSC_POOL_VAULT = 0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed;
    address internal constant BSC_ENTRYPOINT = 0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3;
    address internal constant BSC_KEYSTORE = 0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71;
    address internal constant BSC_ASP_REGISTRY = 0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0;
    address internal constant BSC_RELAY_SWAPS = 0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8;
    address internal constant BSC_FDUSD = 0xc5f0f7b66764F6ec8C8Dff7BA683102295E16409;

    AegisPoolWorkbench internal aegis;
    address internal alice = address(0xA11CE);

    function setUp() public {
        vm.createSelectFork(BSC_RPC, PINNED_BLOCK);
        aegis = new AegisPoolWorkbench(BSC_POOL_VAULT, BSC_ENTRYPOINT, BSC_ASP_REGISTRY, BSC_KEYSTORE);
        vm.deal(alice, 10 ether);
    }

    function testForkLiveBscPrivacyPoolsV2DeploymentWiring() public view {
        assertEq(block.chainid, 56, "must be BSC Mainnet");
        assertEq(block.number, PINNED_BLOCK, "pinned block mismatch");

        AegisPoolWorkbench.LiveV2Telemetry memory t = aegis.readLiveV2Telemetry();
        assertEq(t.poolVault, BSC_POOL_VAULT, "poolVault");
        assertEq(t.aspRegistry, BSC_ASP_REGISTRY, "aspRegistry");
        assertEq(t.keystore, BSC_KEYSTORE, "keystore");
        assertFalse(t.vaultPaused, "live BSC PoolVault must be active");
        assertEq(t.maxStateTreeSize, 4194304, "2^22 state tree capacity");
        assertTrue(t.bnbEnabled, "BNB enabled on live Entrypoint");
        assertEq(t.bnbMinDeposit, 0.02 ether, "live BNB min deposit 0.02 BNB");
        assertGt(t.liveASPRoot, 0, "live ASP root non-zero");
        assertGt(t.liveKeystoreRoot, 0, "live Keystore root non-zero");

        // Verify live FDUSD config and RelaySwaps bytecode presence
        IEntrypointV2.AssetConfig memory fdusdCfg = IEntrypointV2(BSC_ENTRYPOINT).assets(BSC_FDUSD);
        assertTrue(fdusdCfg.enabled, "FDUSD enabled on live BSC Entrypoint");
        assertEq(fdusdCfg.minAmount, 10 ether, "FDUSD min deposit 10 FDUSD");
        assertGt(BSC_RELAY_SWAPS.code.length, 10_000, "RelaySwaps bytecode live on BSC");
    }

    function testForkSyncLiveBscASPRootAndShieldDeposit() public {
        (uint256 aspRoot, bytes memory ipfsCID) = aegis.syncLiveASPRoot();
        assertEq(
            aspRoot,
            14331924461648209772891811220505877190860731420127285764137568122936434448951,
            "exact BSC ASP root at block 141756663"
        );
        assertEq(
            keccak256(ipfsCID),
            keccak256(bytes("bafybeicvumcgr546b3atxot5jqkvxubyszwe7ctshrkzfzrgvsge2fzeeu")),
            "exact BSC ASP IPFS CID"
        );

        // Deposit 0.05 BNB (> live Entrypoint minAmount 0.02 BNB) and verify Ragequit safety on fork
        uint256 c0 = (uint256(keccak256("FORK_COMMIT_1")) % (AegisLeanIMT.SNARK_SCALAR_FIELD - 1)) + 1;
        uint256 n0 = (uint256(keccak256("FORK_NULL_1")) % (AegisLeanIMT.SNARK_SCALAR_FIELD - 1)) + 1;

        vm.prank(alice);
        (, uint256 idx) = aegis.shieldDepositBNB{value: 0.05 ether}(c0);
        uint256 root = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);

        uint256 beforeBal = alice.balance;
        vm.prank(alice);
        uint256 refunded = aegis.ragequitExit(c0, n0, idx, emptySibs, root);
        assertEq(refunded, 0.05 ether, "fork ragequit refunded");
        assertEq(alice.balance - beforeBal, 0.05 ether, "alice refunded on BSC fork");
    }
}
