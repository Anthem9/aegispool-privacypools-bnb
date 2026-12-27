// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {TestBase} from "test/TestBase.sol";
import {AegisLeanIMT} from "src/AegisLeanIMT.sol";
import {AegisPoolWorkbench} from "src/AegisPoolWorkbench.sol";
import {IASPRegistryV2, IEntrypointV2, IKeystoreV2, IPoolVaultV2} from "src/interfaces/IPrivacyPoolsV2.sol";

contract MockASPRegistry is IASPRegistryV2 {
    uint256 public latestASPRoot = 14331924461648209772891811220505877190860731420127285764137568122936434448951;
    bytes public latestIPFSCID = bytes("bafybeicvumcgr546b3atxot5jqkvxubyszwe7ctshrkzfzrgvsge2fzeeu");

    function associationSets(uint256) external view returns (AssociationSetData memory) {
        return AssociationSetData({root: latestASPRoot, ipfsCID: latestIPFSCID});
    }
}

contract MockKeystore is IKeystoreV2 {
    uint256 public currentRoot = 12358572987155404988942398850118673123857326031405272596944284622866778644946;
    uint256 public keystoreRootLiveness = 1200;
    uint256 public maxKeystoreTreeSize = 262144;
    mapping(address => uint256) public nullifyingKeys;
    mapping(address => bytes32) public viewingKeys;

    function isKnownRoot(uint256 r) external view returns (bool) {
        return r == currentRoot;
    }
}

contract MockPoolVault is IPoolVaultV2 {
    address public aspRegistry;
    address public keystore;
    address public depositVerifier = 0x60969D067270ea8538aE83344d941a57e30E11C9;
    address public ragequitVerifier = 0x7c6c7734F1469A5274b8AE4460168e11270559d0;
    uint256 public maxStateTreeSize = 4194304;
    bool public paused;
    mapping(uint256 => uint256) public spentNullifiers;
    mapping(uint256 => uint256) public commitments;

    constructor(address _asp, address _ks) {
        aspRegistry = _asp;
        keystore = _ks;
    }

    function setPaused(bool _p) external {
        paused = _p;
    }
}

contract MockEntrypoint is IEntrypointV2 {
    address public poolVault;
    mapping(address => AssetConfig) internal _configs;

    constructor(address _vault) {
        poolVault = _vault;
        _configs[0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE] = AssetConfig({
            enabled: true,
            minAmount: 0.02 ether,
            vettingFeeBPS: 0,
            maxRelayFee: 0.05 ether
        });
    }

    function assets(address _asset) external view returns (AssetConfig memory) {
        return _configs[_asset];
    }

    function setBnbConfig(bool enabled, uint256 minAmount, uint256 feeBps, uint256 maxRelayFee) external {
        _configs[0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE] = AssetConfig({
            enabled: enabled,
            minAmount: minAmount,
            vettingFeeBPS: feeBps,
            maxRelayFee: maxRelayFee
        });
    }
}

contract AegisPoolWorkbenchTest is TestBase {
    MockASPRegistry internal asp;
    MockKeystore internal ks;
    MockPoolVault internal vault;
    MockEntrypoint internal entry;
    AegisPoolWorkbench internal aegis;

    address internal alice = address(0xA11CE);
    address internal bobStealth = address(0xB0B1);
    address internal carolStealth = address(0xCA01);
    address internal daveStealth = address(0xDA7E);
    address internal relayer = address(0x9E1A);
    address internal attacker = address(0xBAD1);

    function setUp() public {
        asp = new MockASPRegistry();
        ks = new MockKeystore();
        vault = new MockPoolVault(address(asp), address(ks));
        entry = new MockEntrypoint(address(vault));
        aegis = new AegisPoolWorkbench(address(vault), address(entry), address(asp), address(ks));

        vm.deal(alice, 100 ether);
        vm.deal(attacker, 10 ether);
        vm.deal(address(this), 20 ether);
    }

    function _commit(uint256 seed) internal pure returns (uint256) {
        return (uint256(keccak256(abi.encodePacked("COMMIT", seed))) % (AegisLeanIMT.SNARK_SCALAR_FIELD - 1)) + 1;
    }

    function _nullifier(uint256 seed) internal pure returns (uint256) {
        return (uint256(keccak256(abi.encodePacked("NULLIFIER", seed))) % (AegisLeanIMT.SNARK_SCALAR_FIELD - 1)) + 1;
    }

    function testSyncLiveASPSnapshotAndTelemetry() public {
        AegisPoolWorkbench.LiveV2Telemetry memory t = aegis.readLiveV2Telemetry();
        assertEq(t.poolVault, address(vault), "vault mismatch");
        assertEq(t.liveASPRoot, asp.latestASPRoot(), "asp root mismatch");
        assertEq(t.maxStateTreeSize, 4194304, "tree size mismatch");
        assertTrue(t.bnbEnabled, "bnb should be enabled");
        assertEq(t.bnbMinDeposit, 0.02 ether, "min deposit mismatch");

        (uint256 root, bytes memory cid) = aegis.syncLiveASPRoot();
        assertEq(root, asp.latestASPRoot(), "synced root mismatch");
        assertTrue(aegis.knownASPRoots(root), "root not registered");
        assertEq(keccak256(cid), keccak256(bytes("bafybeicvumcgr546b3atxot5jqkvxubyszwe7ctshrkzfzrgvsge2fzeeu")), "cid mismatch");
    }

    function testShieldedDepositEnforcesMinAmountAndUpdatesLeanIMT() public {
        uint256 c0 = _commit(1);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.BelowMinDeposit.selector, 0.01 ether, 0.02 ether));
        aegis.shieldDepositBNB{value: 0.01 ether}(c0);

        vm.prank(alice);
        (uint256 label0, uint256 idx0) = aegis.shieldDepositBNB{value: 1 ether}(c0);
        assertEq(idx0, 0, "idx0");
        assertEq(aegis.currentStateTreeSize(), 1, "tree size 1");
        assertEq(aegis.currentStateRoot(), c0, "1-leaf LeanIMT root equals leaf");
        assertEq(aegis.totalShieldedBnb(), 1 ether, "shielded bnb");
        assertTrue(label0 > 0 && label0 < AegisLeanIMT.SNARK_SCALAR_FIELD, "label in field");

        // Insert 2nd leaf -> root = hashPair(c0, c1)
        uint256 c1 = _commit(2);
        vm.prank(alice);
        (, uint256 idx1) = aegis.shieldDepositBNB{value: 0.5 ether}(c1);
        assertEq(idx1, 1, "idx1");
        assertEq(aegis.currentStateRoot(), AegisLeanIMT.hashPair(c0, c1), "2-leaf LeanIMT root");
    }

    function testComplianceReceiptAndPrivate1x3PayrollSplit() public {
        uint256 c0 = _commit(10);
        uint256 c1 = _commit(11);

        vm.prank(alice);
        (uint256 label0, uint256 idx0) = aegis.shieldDepositBNB{value: 3 ether}(c0);
        vm.prank(alice);
        (uint256 label1, ) = aegis.shieldDepositBNB{value: 1 ether}(c1);

        // Approve both labels in ASP LeanIMT
        aegis.approveLabelInLocalASP(label0);
        uint256 aspRoot = aegis.approveLabelInLocalASP(label1);
        uint256 stateRoot = aegis.currentStateRoot();

        uint256[] memory stateSibs = new uint256[](1);
        stateSibs[0] = c1;
        uint256[] memory aspSibs = new uint256[](1);
        aspSibs[0] = label1;

        // Issue ZK Compliance Innocence Receipt
        bytes32 viewingTag = keccak256("CFO_AUDIT_Q4_2026");
        bytes32 receiptId = aegis.issueComplianceReceipt(label0, 0, aspSibs, aspRoot, viewingTag);
        (uint256 rAsp, , bytes32 rTag, , bool valid) = aegis.complianceReceipts(receiptId);
        assertTrue(valid, "receipt valid");
        assertEq(rAsp, aspRoot, "receipt asp root");
        assertEq(rTag, viewingTag, "receipt viewing tag");

        // Execute 1x3 Private Payroll Split (1.2 + 1.0 + 0.79 + 0.01 relayFee = 3.0 BNB)
        AegisPoolWorkbench.SplitOutput[] memory outs = new AegisPoolWorkbench.SplitOutput[](3);
        outs[0] = AegisPoolWorkbench.SplitOutput(_commit(101), 1.2 ether, bobStealth, keccak256("eph1"), 0x1a);
        outs[1] = AegisPoolWorkbench.SplitOutput(_commit(102), 1.0 ether, carolStealth, keccak256("eph2"), 0x2b);
        outs[2] = AegisPoolWorkbench.SplitOutput(_commit(103), 0.79 ether, daveStealth, keccak256("eph3"), 0x3c);

        uint256 null0 = _nullifier(10);
        uint256 relayerBefore = relayer.balance;
        uint256 newRoot = aegis.executeShieldedSplit(
            c0,
            null0,
            idx0,
            stateSibs,
            stateRoot,
            0,
            aspSibs,
            aspRoot,
            0.01 ether,
            payable(relayer),
            keccak256("PAYROLL_DEC_2026"),
            outs
        );

        assertTrue(newRoot != stateRoot, "state root advanced");
        assertEq(aegis.currentStateTreeSize(), 5, "2 initial + 3 split commitments");
        assertEq(relayer.balance - relayerBefore, 0.01 ether, "relayer paid");
        assertGt(aegis.spentNullifiers(null0), 0, "nullifier spent");

        // Double-spend must revert
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.NullifierAlreadySpent.selector, null0));
        aegis.executeShieldedSplit(
            c0, null0, idx0, stateSibs, stateRoot, 0, aspSibs, aspRoot,
            0.01 ether, payable(relayer), keccak256("REPLAY"), outs
        );
    }

    function testSplitRejectsValueInflationAndRelayFeeOverCap() public {
        uint256 c0 = _commit(20);
        vm.prank(alice);
        (uint256 label0, uint256 idx0) = aegis.shieldDepositBNB{value: 1 ether}(c0);
        uint256 aspRoot = aegis.approveLabelInLocalASP(label0);
        uint256 stateRoot = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);

        // 1. Value inflation attack: outputs sum to 1.1 ETH > 1.0 ETH
        AegisPoolWorkbench.SplitOutput[] memory badOuts = new AegisPoolWorkbench.SplitOutput[](1);
        badOuts[0] = AegisPoolWorkbench.SplitOutput(_commit(21), 1.1 ether, bobStealth, bytes32(uint256(1)), 0xaa);
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.ValueConservationViolated.selector, 1 ether, 1.1 ether));
        aegis.executeShieldedSplit(c0, _nullifier(20), idx0, emptySibs, stateRoot, 0, emptySibs, aspRoot, 0, payable(relayer), bytes32(0), badOuts);

        // 2. Relay fee over Entrypoint maxRelayFee (0.05 ether)
        AegisPoolWorkbench.SplitOutput[] memory okOuts = new AegisPoolWorkbench.SplitOutput[](1);
        okOuts[0] = AegisPoolWorkbench.SplitOutput(_commit(22), 0.9 ether, bobStealth, bytes32(uint256(2)), 0xbb);
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.RelayFeeExceedsCap.selector, 0.1 ether, 0.05 ether));
        aegis.executeShieldedSplit(c0, _nullifier(20), idx0, emptySibs, stateRoot, 0, emptySibs, aspRoot, 0.1 ether, payable(relayer), bytes32(0), okOuts);
    }

    function testPrivateRelaySwapWithSlippageProtection() public {
        uint256 c0 = _commit(30);
        vm.prank(alice);
        (uint256 label0, uint256 idx0) = aegis.shieldDepositBNB{value: 2 ether}(c0);
        uint256 aspRoot = aegis.approveLabelInLocalASP(label0);
        uint256 stateRoot = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);
        address fdusd = 0xc5f0f7b66764F6ec8C8Dff7BA683102295E16409;

        // 1 BNB = 640 FDUSD -> 1.98 BNB * 640 = 1267.2 FDUSD; slippage revert if minOut = 1300
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.SlippageExceeded.selector, 1267.2 ether, 1300 ether));
        aegis.executeShieldedRelaySwap(
            c0, _nullifier(30), idx0, emptySibs, stateRoot, 0, emptySibs, aspRoot,
            fdusd, 640 ether, 1300 ether, 0.02 ether, payable(relayer), payable(bobStealth)
        );

        // Valid swap settles atomically to unlinkable stealthRecipient
        uint256 bobBefore = bobStealth.balance;
        uint256 relayerBefore = relayer.balance;
        uint256 amountOut = aegis.executeShieldedRelaySwap(
            c0, _nullifier(30), idx0, emptySibs, stateRoot, 0, emptySibs, aspRoot,
            fdusd, 640 ether, 1260 ether, 0.02 ether, payable(relayer), payable(bobStealth)
        );
        assertEq(amountOut, 1267.2 ether, "quoted fdusd out");
        assertEq(bobStealth.balance - bobBefore, 1.98 ether, "stealth payout");
        assertEq(relayer.balance - relayerBefore, 0.02 ether, "relayer swap fee");
    }

    function testShieldedYieldAccrualAndUnlinkableRedemption() public {
        uint256 cYield = _commit(40);
        vm.prank(alice);
        (uint256 labelY, uint256 shares, uint256 idxY) = aegis.depositShieldedYield{value: 4 ether}(cYield);
        assertEq(shares, 4 ether, "initial 1:1 yield shares");

        // Simulate +6.5% APY accrual (index 1.00 -> 1.065) backed by yield injection
        aegis.accrueYield{value: 0.26 ether}(1.065 ether);
        uint256 aspRoot = aegis.approveLabelInLocalASP(labelY);
        uint256 stateRoot = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);

        uint256 carolBefore = carolStealth.balance;
        (uint256 payout, uint256 accrued) = aegis.redeemShieldedYield(
            cYield, _nullifier(40), idxY, emptySibs, stateRoot, 0, emptySibs, aspRoot, payable(carolStealth)
        );

        assertEq(payout, 4.26 ether, "principal + yield");
        assertEq(accrued, 0.26 ether, "accrued yield");
        assertEq(carolStealth.balance - carolBefore, 4.26 ether, "carol received yield payout");
        assertEq(aegis.totalYieldShares(), 0, "shares burned");
    }

    function testNonCustodialRagequitBypassesASPExclusion() public {
        uint256 c0 = _commit(50);
        vm.prank(alice);
        (, uint256 idx0) = aegis.shieldDepositBNB{value: 1.5 ether}(c0);
        uint256 stateRoot = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);

        // NOTE: Alice's label is NEVER approved in the ASP!
        // Attacker cannot ragequit Alice's deposit:
        vm.prank(attacker);
        vm.expectRevert(abi.encodeWithSelector(AegisPoolWorkbench.UnauthorizedRagequit.selector, attacker, alice));
        aegis.ragequitExit(c0, _nullifier(50), idx0, emptySibs, stateRoot);

        // Alice unconditionally exits 100% of her funds without needing any ASP proof:
        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        uint256 refunded = aegis.ragequitExit(c0, _nullifier(50), idx0, emptySibs, stateRoot);
        assertEq(refunded, 1.5 ether, "full refund");
        assertEq(alice.balance - aliceBefore, 1.5 ether, "alice balance restored");
        assertEq(aegis.totalShieldedBnb(), 0, "shielded bnb zeroed");
    }

    function testFuzzValueConservationOnSplit(uint96 depositAmt, uint16 splitBps) public {
        uint256 amt = uint256(depositAmt % 10 ether) + 0.05 ether;
        uint256 bps = uint256(splitBps % 9000) + 500; // 5%..95%
        uint256 fee = 0.005 ether;
        uint256 net = amt - fee;
        uint256 outA = (net * bps) / 10_000;
        uint256 outB = net - outA;

        vm.deal(alice, amt + 1 ether);
        uint256 cIn = _commit(uint256(depositAmt) + 9999);
        vm.prank(alice);
        (uint256 lbl, uint256 idx) = aegis.shieldDepositBNB{value: amt}(cIn);
        uint256 aspRoot = aegis.approveLabelInLocalASP(lbl);
        uint256 stateRoot = aegis.currentStateRoot();
        uint256[] memory emptySibs = new uint256[](0);

        AegisPoolWorkbench.SplitOutput[] memory outs = new AegisPoolWorkbench.SplitOutput[](2);
        outs[0] = AegisPoolWorkbench.SplitOutput(_commit(uint256(depositAmt) + 10001), outA, bobStealth, bytes32(uint256(1)), 0x01);
        outs[1] = AegisPoolWorkbench.SplitOutput(_commit(uint256(depositAmt) + 10002), outB, carolStealth, bytes32(uint256(2)), 0x02);

        aegis.executeShieldedSplit(cIn, _nullifier(uint256(depositAmt) + 9999), idx, emptySibs, stateRoot, 0, emptySibs, aspRoot, fee, payable(relayer), bytes32(0), outs);
        assertEq(outA + outB + fee, amt, "exact conservation");
    }
}
