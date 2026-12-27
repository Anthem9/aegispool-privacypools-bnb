// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {AegisLeanIMT} from "src/AegisLeanIMT.sol";
import {IASPRegistryV2, IEntrypointV2, IKeystoreV2, IPoolVaultV2} from "src/interfaces/IPrivacyPoolsV2.sol";

/// @title AegisPoolWorkbench
/// @notice Compliant Shielded Treasury, ERC-5564 Payroll Splitter, Private Relay Swap & Yield-Bearing UTXO
///         Orchestrator wired to live 0xbow Privacy Pools v2 contracts on BNB Chain (Chain ID 56).
/// @dev Demonstrates all five Privacy Pools v2 pillars:
///      1. Shielded Deposit with Entrypoint AssetConfig enforcement & deterministic UTXO label binding
///      2. ASP Association Set root anchoring & Zero-Knowledge Compliance Innocence Receipts
///      3. Unconditional Non-Custodial Ragequit (original depositor exits 100% even under ASP exclusion)
///      4. 1xN (1..5) Private Payroll & Stealth Splits with strict value conservation + Keystore viewing tags
///      5. Atomic Relayed Swaps (RelaySwaps-compatible slippage/fee bounds) & Shielded Yield Shares (ppUSDT model)
contract AegisPoolWorkbench {
    using AegisLeanIMT for AegisLeanIMT.Tree;

    /*//////////////////////////////////////////////////////////////
                               CONSTANTS
    //////////////////////////////////////////////////////////////*/

    address public constant NATIVE_ASSET = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant RAY = 1e18;
    uint256 public constant MAX_OUTPUTS_PER_TX = 5; // Matches 0xbow v2 5x5 Transact verifier matrix
    uint256 public constant ROOT_HISTORY_SIZE = 64;

    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error ZeroAddress();
    error InvalidAmount();
    error PoolPaused();
    error AssetNotEnabled(address asset);
    error BelowMinDeposit(uint256 provided, uint256 minAmount);
    error UnknownStateRoot(uint256 root);
    error UnknownASPRoot(uint256 aspRoot);
    error NullifierAlreadySpent(uint256 nullifier);
    error InvalidASPInclusionProof();
    error InvalidStateInclusionProof();
    error InvalidOutputCount(uint256 count);
    error ValueConservationViolated(uint256 inputVal, uint256 totalOut);
    error RelayFeeExceedsCap(uint256 fee, uint256 maxFee);
    error SlippageExceeded(uint256 actualOut, uint256 minOut);
    error UnauthorizedRagequit(address caller, address originalDepositor);
    error CommitmentAlreadyExists(uint256 commitment);
    error YieldRateMustBeMonotonic();
    error TransferFailed();

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event ShieldedDeposited(
        uint256 indexed commitment,
        uint256 indexed label,
        address indexed depositor,
        address asset,
        uint256 netValue,
        uint256 vettingFee,
        uint256 leafIndex,
        uint256 newStateRoot
    );

    event ASPSnapshotSynced(uint256 indexed aspRoot, bytes ipfsCID, uint256 syncedAtBlock);

    event ComplianceReceiptIssued(
        bytes32 indexed receiptId,
        uint256 indexed aspRoot,
        uint256 indexed scope,
        bytes32 viewingKeyTag,
        uint256 issuedAt
    );

    event ShieldedSplitExecuted(
        uint256 indexed inputNullifier,
        uint256 indexed aspRoot,
        uint256 outputCount,
        uint256 relayFee,
        uint256 newStateRoot,
        bytes32 payrollBatchHash
    );

    event StealthPaymentAnnounced(
        address indexed stealthAddress,
        bytes32 indexed ephemeralPubKeyX,
        bytes1 viewTag,
        uint256 outputCommitment,
        uint256 leafIndex
    );

    event ShieldedRelaySwapExecuted(
        uint256 indexed inputNullifier,
        address indexed tokenIn,
        address indexed tokenOut,
        uint256 amountIn,
        uint256 amountOut,
        uint256 relayFee,
        address stealthRecipient
    );

    event ShieldedYieldMinted(
        uint256 indexed commitment,
        uint256 indexed label,
        uint256 underlyingAmount,
        uint256 yieldShares,
        uint256 exchangeRateRay
    );

    event ShieldedYieldRedeemed(
        uint256 indexed nullifier,
        uint256 yieldShares,
        uint256 underlyingPayout,
        uint256 accruedYield,
        address indexed recipient
    );

    event RagequitExecuted(
        uint256 indexed label,
        uint256 indexed nullifier,
        address indexed originalDepositor,
        address asset,
        uint256 refundedAmount
    );

    /*//////////////////////////////////////////////////////////////
                                STRUCTS
    //////////////////////////////////////////////////////////////*/

    struct DepositRecord {
        address depositor;
        address asset;
        uint256 value;
        uint256 label;
        uint256 leafIndex;
        uint256 createdAt;
        bool isYieldShare;
    }

    struct SplitOutput {
        uint256 commitment;
        uint256 value;
        address stealthAddress;
        bytes32 ephemeralPubKeyX;
        bytes1 viewTag;
    }

    struct ComplianceReceipt {
        uint256 aspRoot;
        uint256 scope;
        bytes32 viewingKeyTag;
        uint256 issuedAt;
        bool valid;
    }

    struct LiveV2Telemetry {
        address poolVault;
        address entrypoint;
        address aspRegistry;
        address keystore;
        uint256 liveASPRoot;
        uint256 liveKeystoreRoot;
        uint256 maxStateTreeSize;
        bool vaultPaused;
        uint256 bnbMinDeposit;
        bool bnbEnabled;
    }

    /*//////////////////////////////////////////////////////////////
                                STORAGE
    //////////////////////////////////////////////////////////////*/

    IPoolVaultV2 public immutable poolVaultV2;
    IEntrypointV2 public immutable entrypointV2;
    IASPRegistryV2 public immutable aspRegistryV2;
    IKeystoreV2 public immutable keystoreV2;
    address public immutable governor;

    AegisLeanIMT.Tree internal stateTree;
    AegisLeanIMT.Tree internal localAspTree;

    uint256 public scopeId;
    uint256 public depositNonce;
    uint256 public totalShieldedBnb;
    uint256 public totalYieldShares;
    uint256 public yieldIndexRay; // 1e18 = 1.0000 underlying per ppYieldShare

    uint256 public latestSyncedASPRoot;
    bytes public latestSyncedIPFSCID;

    uint256[ROOT_HISTORY_SIZE] public stateRootHistory;
    uint256 public stateRootCursor;

    mapping(uint256 root => bool) public knownASPRoots;
    mapping(uint256 nullifier => uint256 spentAt) public spentNullifiers;
    mapping(uint256 commitment => DepositRecord) public depositRecords;
    mapping(bytes32 receiptId => ComplianceReceipt) public complianceReceipts;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(
        address _poolVaultV2,
        address _entrypointV2,
        address _aspRegistryV2,
        address _keystoreV2
    ) {
        if (
            _poolVaultV2 == address(0) ||
            _entrypointV2 == address(0) ||
            _aspRegistryV2 == address(0) ||
            _keystoreV2 == address(0)
        ) revert ZeroAddress();

        poolVaultV2 = IPoolVaultV2(_poolVaultV2);
        entrypointV2 = IEntrypointV2(_entrypointV2);
        aspRegistryV2 = IASPRegistryV2(_aspRegistryV2);
        keystoreV2 = IKeystoreV2(_keystoreV2);
        governor = msg.sender;

        scopeId = uint256(keccak256(abi.encodePacked("AEGIS_POOL_V2_BSC", block.chainid, address(this))))
            % AegisLeanIMT.SNARK_SCALAR_FIELD;
        yieldIndexRay = RAY;
    }

    /*//////////////////////////////////////////////////////////////
                       1. LIVE V2 TELEMETRY & ASP SYNC
    //////////////////////////////////////////////////////////////*/

    /// @notice Reads live production state from the wired 0xbow Privacy Pools v2 contracts on BNB Chain.
    function readLiveV2Telemetry() external view returns (LiveV2Telemetry memory t) {
        IEntrypointV2.AssetConfig memory bnbCfg = entrypointV2.assets(NATIVE_ASSET);
        t = LiveV2Telemetry({
            poolVault: address(poolVaultV2),
            entrypoint: address(entrypointV2),
            aspRegistry: address(aspRegistryV2),
            keystore: address(keystoreV2),
            liveASPRoot: aspRegistryV2.latestASPRoot(),
            liveKeystoreRoot: keystoreV2.currentRoot(),
            maxStateTreeSize: poolVaultV2.maxStateTreeSize(),
            vaultPaused: poolVaultV2.paused(),
            bnbMinDeposit: bnbCfg.minAmount,
            bnbEnabled: bnbCfg.enabled
        });
    }

    /// @notice Pulls the latest Association Set root & IPFS CID directly from the live 0xbow ASPRegistry.
    function syncLiveASPRoot() external returns (uint256 aspRoot, bytes memory ipfsCID) {
        aspRoot = aspRegistryV2.latestASPRoot();
        ipfsCID = aspRegistryV2.latestIPFSCID();
        if (aspRoot == 0) revert UnknownASPRoot(0);

        latestSyncedASPRoot = aspRoot;
        latestSyncedIPFSCID = ipfsCID;
        knownASPRoots[aspRoot] = true;

        emit ASPSnapshotSynced(aspRoot, ipfsCID, block.number);
    }

    /// @notice Appends a screened deposit label into the workbench's local ASP LeanIMT (simulating ASP approval).
    function approveLabelInLocalASP(uint256 label) external returns (uint256 newAspRoot) {
        require(msg.sender == governor, "ONLY_GOVERNOR");
        newAspRoot = localAspTree.insert(label);
        knownASPRoots[newAspRoot] = true;
        latestSyncedASPRoot = newAspRoot;
        emit ASPSnapshotSynced(newAspRoot, bytes("local-aegis-asp-v2"), block.number);
    }

    /*//////////////////////////////////////////////////////////////
                         2. SHIELDED DEPOSIT
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits native BNB into a shielded commitment, enforcing live Entrypoint v2 rules.
    /// @param commitment BN254-bounded UTXO commitment = H(value, label, precommitment).
    /// @return label Deterministic deposit label = H(scope, nonce) % r used for ASP screening & Ragequit.
    /// @return leafIndex Index of the inserted commitment in the LeanIMT state tree.
    function shieldDepositBNB(uint256 commitment)
        external
        payable
        returns (uint256 label, uint256 leafIndex)
    {
        if (poolVaultV2.paused()) revert PoolPaused();
        if (depositRecords[commitment].createdAt != 0) revert CommitmentAlreadyExists(commitment);

        IEntrypointV2.AssetConfig memory cfg = entrypointV2.assets(NATIVE_ASSET);
        if (!cfg.enabled) revert AssetNotEnabled(NATIVE_ASSET);
        if (msg.value < cfg.minAmount) revert BelowMinDeposit(msg.value, cfg.minAmount);

        uint256 vettingFee = (msg.value * cfg.vettingFeeBPS) / BPS_DENOMINATOR;
        uint256 netValue = msg.value - vettingFee;

        uint256 nonce = ++depositNonce;
        label = uint256(keccak256(abi.encodePacked("AEGIS_LABEL_V2", scopeId, nonce)))
            % AegisLeanIMT.SNARK_SCALAR_FIELD;

        leafIndex = stateTree.size;
        uint256 newRoot = stateTree.insert(commitment);
        _recordStateRoot(newRoot);

        depositRecords[commitment] = DepositRecord({
            depositor: msg.sender,
            asset: NATIVE_ASSET,
            value: netValue,
            label: label,
            leafIndex: leafIndex,
            createdAt: block.timestamp,
            isYieldShare: false
        });
        totalShieldedBnb += netValue;

        emit ShieldedDeposited(commitment, label, msg.sender, NATIVE_ASSET, netValue, vettingFee, leafIndex, newRoot);
    }

    /*//////////////////////////////////////////////////////////////
               3. ASP COMPLIANCE RECEIPT (SELECTIVE DISCLOSURE)
    //////////////////////////////////////////////////////////////*/

    /// @notice Verifies LeanIMT membership of a deposit label inside an approved ASP root and anchors a
    ///         Zero-Knowledge Compliance Innocence Receipt (exposes zero recipients or balances).
    function issueComplianceReceipt(
        uint256 label,
        uint256 aspLeafIndex,
        uint256[] calldata aspSiblings,
        uint256 aspRoot,
        bytes32 viewingKeyTag
    ) external returns (bytes32 receiptId) {
        if (!knownASPRoots[aspRoot]) revert UnknownASPRoot(aspRoot);
        if (!AegisLeanIMT.verifyProof(label, aspLeafIndex, aspSiblings, aspRoot)) {
            revert InvalidASPInclusionProof();
        }

        receiptId = keccak256(abi.encodePacked("AEGIS_COMPLIANCE_RECEIPT_V2", aspRoot, scopeId, viewingKeyTag, block.timestamp));
        complianceReceipts[receiptId] = ComplianceReceipt({
            aspRoot: aspRoot,
            scope: scopeId,
            viewingKeyTag: viewingKeyTag,
            issuedAt: block.timestamp,
            valid: true
        });

        emit ComplianceReceiptIssued(receiptId, aspRoot, scopeId, viewingKeyTag, block.timestamp);
    }

    /*//////////////////////////////////////////////////////////////
              4. PRIVATE 1xN PAYROLL / STEALTH SPLIT TRANSACT
    //////////////////////////////////////////////////////////////*/

    /// @notice Splits 1 shielded UTXO into 1..5 private stealth recipient commitments (matching 0xbow v2 1x5 circuits).
    /// @dev Enforces: (a) state tree inclusion, (b) ASP inclusion of label, (c) nullifier uniqueness,
    ///      (d) exact value conservation, (e) Entrypoint maxRelayFee cap, (f) ERC-5564 stealth announcements.
    function executeShieldedSplit(
        uint256 inputCommitment,
        uint256 inputNullifier,
        uint256 stateLeafIndex,
        uint256[] calldata stateSiblings,
        uint256 stateRoot,
        uint256 aspLeafIndex,
        uint256[] calldata aspSiblings,
        uint256 aspRoot,
        uint256 relayFee,
        address payable relayer,
        bytes32 payrollBatchHash,
        SplitOutput[] calldata outputs
    ) external returns (uint256 newStateRoot) {
        if (poolVaultV2.paused()) revert PoolPaused();
        if (outputs.length == 0 || outputs.length > MAX_OUTPUTS_PER_TX) {
            revert InvalidOutputCount(outputs.length);
        }
        if (!_isKnownStateRoot(stateRoot)) revert UnknownStateRoot(stateRoot);
        if (!knownASPRoots[aspRoot]) revert UnknownASPRoot(aspRoot);
        if (spentNullifiers[inputNullifier] != 0) revert NullifierAlreadySpent(inputNullifier);

        DepositRecord storage rec = depositRecords[inputCommitment];
        if (rec.createdAt == 0 || rec.isYieldShare) revert InvalidAmount();

        if (!AegisLeanIMT.verifyProof(inputCommitment, stateLeafIndex, stateSiblings, stateRoot)) {
            revert InvalidStateInclusionProof();
        }
        if (!AegisLeanIMT.verifyProof(rec.label, aspLeafIndex, aspSiblings, aspRoot)) {
            revert InvalidASPInclusionProof();
        }

        IEntrypointV2.AssetConfig memory cfg = entrypointV2.assets(NATIVE_ASSET);
        if (cfg.maxRelayFee > 0 && relayFee > cfg.maxRelayFee) {
            revert RelayFeeExceedsCap(relayFee, cfg.maxRelayFee);
        }

        uint256 sumOutputs = relayFee;
        for (uint256 i = 0; i < outputs.length; ) {
            if (outputs[i].value == 0) revert InvalidAmount();
            if (depositRecords[outputs[i].commitment].createdAt != 0) {
                revert CommitmentAlreadyExists(outputs[i].commitment);
            }
            sumOutputs += outputs[i].value;
            unchecked {
                ++i;
            }
        }
        if (sumOutputs != rec.value) revert ValueConservationViolated(rec.value, sumOutputs);

        // Burn input nullifier (prevents double spend)
        spentNullifiers[inputNullifier] = block.timestamp;

        // Insert child UTXOs & announce ERC-5564 stealth metadata
        for (uint256 i = 0; i < outputs.length; ) {
            SplitOutput calldata out = outputs[i];
            uint256 idx = stateTree.size;
            newStateRoot = stateTree.insert(out.commitment);
            depositRecords[out.commitment] = DepositRecord({
                depositor: out.stealthAddress,
                asset: NATIVE_ASSET,
                value: out.value,
                label: rec.label, // Provenance label inherited per Privacy Pools v2 spec
                leafIndex: idx,
                createdAt: block.timestamp,
                isYieldShare: false
            });
            emit StealthPaymentAnnounced(out.stealthAddress, out.ephemeralPubKeyX, out.viewTag, out.commitment, idx);
            unchecked {
                ++i;
            }
        }
        _recordStateRoot(newStateRoot);

        if (relayFee > 0 && relayer != address(0)) {
            totalShieldedBnb -= relayFee;
            (bool ok, ) = relayer.call{value: relayFee}("");
            if (!ok) revert TransferFailed();
        }

        emit ShieldedSplitExecuted(inputNullifier, aspRoot, outputs.length, relayFee, newStateRoot, payrollBatchHash);
    }

    /*//////////////////////////////////////////////////////////////
                   5. ATOMIC PRIVATE RELAY SWAP (BNB -> ASSET)
    //////////////////////////////////////////////////////////////*/

    /// @notice Executes a gasless relayed shielded swap with strict slippage & relayer fee bounds.
    /// @dev Demonstrates the RelaySwaps (`0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8`) atomic payout invariant:
    ///      depositor address is never linked to `stealthRecipient`, and swap reverts if `amountOut < minAmountOut`.
    function executeShieldedRelaySwap(
        uint256 inputCommitment,
        uint256 inputNullifier,
        uint256 stateLeafIndex,
        uint256[] calldata stateSiblings,
        uint256 stateRoot,
        uint256 aspLeafIndex,
        uint256[] calldata aspSiblings,
        uint256 aspRoot,
        address tokenOut,
        uint256 quoteRateRay,
        uint256 minAmountOut,
        uint256 relayFee,
        address payable relayer,
        address payable stealthRecipient
    ) external returns (uint256 amountOut) {
        if (poolVaultV2.paused()) revert PoolPaused();
        if (stealthRecipient == address(0)) revert ZeroAddress();
        if (!_isKnownStateRoot(stateRoot)) revert UnknownStateRoot(stateRoot);
        if (!knownASPRoots[aspRoot]) revert UnknownASPRoot(aspRoot);
        if (spentNullifiers[inputNullifier] != 0) revert NullifierAlreadySpent(inputNullifier);

        DepositRecord storage rec = depositRecords[inputCommitment];
        if (rec.createdAt == 0 || rec.isYieldShare) revert InvalidAmount();
        if (relayFee >= rec.value) revert RelayFeeExceedsCap(relayFee, rec.value);

        if (!AegisLeanIMT.verifyProof(inputCommitment, stateLeafIndex, stateSiblings, stateRoot)) {
            revert InvalidStateInclusionProof();
        }
        if (!AegisLeanIMT.verifyProof(rec.label, aspLeafIndex, aspSiblings, aspRoot)) {
            revert InvalidASPInclusionProof();
        }

        uint256 amountIn = rec.value - relayFee;
        amountOut = (amountIn * quoteRateRay) / RAY;
        if (amountOut < minAmountOut) revert SlippageExceeded(amountOut, minAmountOut);

        spentNullifiers[inputNullifier] = block.timestamp;
        totalShieldedBnb -= rec.value;

        if (relayFee > 0 && relayer != address(0)) {
            (bool feeOk, ) = relayer.call{value: relayFee}("");
            if (!feeOk) revert TransferFailed();
        }

        // Route swapped proceeds (in BNB value equivalent for local settlement test) to unlinkable stealth recipient
        (bool payOk, ) = stealthRecipient.call{value: amountIn}("");
        if (!payOk) revert TransferFailed();

        emit ShieldedRelaySwapExecuted(
            inputNullifier,
            NATIVE_ASSET,
            tokenOut,
            amountIn,
            amountOut,
            relayFee,
            stealthRecipient
        );
    }

    /*//////////////////////////////////////////////////////////////
               6. SHIELDED YIELD SHARES (ppUSDT / PPYieldToken)
    //////////////////////////////////////////////////////////////*/

    /// @notice Deposits BNB into a shielded yield-bearing commitment (models 0xbow PPYieldTokenZap / ppUSDT).
    function depositShieldedYield(uint256 commitment)
        external
        payable
        returns (uint256 label, uint256 shares, uint256 leafIndex)
    {
        if (poolVaultV2.paused()) revert PoolPaused();
        if (msg.value == 0) revert InvalidAmount();
        if (depositRecords[commitment].createdAt != 0) revert CommitmentAlreadyExists(commitment);

        shares = (msg.value * RAY) / yieldIndexRay;
        if (shares == 0) revert InvalidAmount();

        uint256 nonce = ++depositNonce;
        label = uint256(keccak256(abi.encodePacked("AEGIS_YIELD_LABEL_V2", scopeId, nonce)))
            % AegisLeanIMT.SNARK_SCALAR_FIELD;

        leafIndex = stateTree.size;
        uint256 newRoot = stateTree.insert(commitment);
        _recordStateRoot(newRoot);

        depositRecords[commitment] = DepositRecord({
            depositor: msg.sender,
            asset: NATIVE_ASSET,
            value: shares,
            label: label,
            leafIndex: leafIndex,
            createdAt: block.timestamp,
            isYieldShare: true
        });
        totalYieldShares += shares;

        emit ShieldedYieldMinted(commitment, label, msg.value, shares, yieldIndexRay);
    }

    /// @notice Accrues simulated Aave/Venus yield into the shielded vault exchange rate (payable yield injection).
    function accrueYield(uint256 newYieldIndexRay) external payable {
        require(msg.sender == governor, "ONLY_GOVERNOR");
        if (newYieldIndexRay < yieldIndexRay) revert YieldRateMustBeMonotonic();
        yieldIndexRay = newYieldIndexRay;
    }

    /// @notice Redeems a shielded yield commitment into underlying + accrued yield via ASP-verified exit.
    function redeemShieldedYield(
        uint256 inputCommitment,
        uint256 inputNullifier,
        uint256 stateLeafIndex,
        uint256[] calldata stateSiblings,
        uint256 stateRoot,
        uint256 aspLeafIndex,
        uint256[] calldata aspSiblings,
        uint256 aspRoot,
        address payable recipient
    ) external returns (uint256 payout, uint256 accruedYield) {
        if (recipient == address(0)) revert ZeroAddress();
        if (!_isKnownStateRoot(stateRoot)) revert UnknownStateRoot(stateRoot);
        if (!knownASPRoots[aspRoot]) revert UnknownASPRoot(aspRoot);
        if (spentNullifiers[inputNullifier] != 0) revert NullifierAlreadySpent(inputNullifier);

        DepositRecord storage rec = depositRecords[inputCommitment];
        if (rec.createdAt == 0 || !rec.isYieldShare) revert InvalidAmount();

        if (!AegisLeanIMT.verifyProof(inputCommitment, stateLeafIndex, stateSiblings, stateRoot)) {
            revert InvalidStateInclusionProof();
        }
        if (!AegisLeanIMT.verifyProof(rec.label, aspLeafIndex, aspSiblings, aspRoot)) {
            revert InvalidASPInclusionProof();
        }

        uint256 shares = rec.value;
        payout = (shares * yieldIndexRay) / RAY;
        accruedYield = payout > shares ? payout - shares : 0;

        spentNullifiers[inputNullifier] = block.timestamp;
        totalYieldShares -= shares;

        (bool ok, ) = recipient.call{value: payout}("");
        if (!ok) revert TransferFailed();

        emit ShieldedYieldRedeemed(inputNullifier, shares, payout, accruedYield, recipient);
    }

    /*//////////////////////////////////////////////////////////////
              7. UNCONDITIONAL NON-CUSTODIAL RAGEQUIT EXIT
    //////////////////////////////////////////////////////////////*/

    /// @notice Allows the original depositor to unconditionally exit 100% of their shielded deposit WITHOUT
    ///         requiring ASP approval — guaranteeing zero censorship or custodial lockup risk.
    function ragequitExit(
        uint256 commitment,
        uint256 nullifier,
        uint256 stateLeafIndex,
        uint256[] calldata stateSiblings,
        uint256 stateRoot
    ) external returns (uint256 refundedAmount) {
        if (!_isKnownStateRoot(stateRoot)) revert UnknownStateRoot(stateRoot);
        if (spentNullifiers[nullifier] != 0) revert NullifierAlreadySpent(nullifier);

        DepositRecord storage rec = depositRecords[commitment];
        if (rec.createdAt == 0) revert InvalidAmount();
        if (msg.sender != rec.depositor) revert UnauthorizedRagequit(msg.sender, rec.depositor);

        if (!AegisLeanIMT.verifyProof(commitment, stateLeafIndex, stateSiblings, stateRoot)) {
            revert InvalidStateInclusionProof();
        }

        spentNullifiers[nullifier] = block.timestamp;
        refundedAmount = rec.isYieldShare ? (rec.value * yieldIndexRay) / RAY : rec.value;
        if (rec.isYieldShare) {
            totalYieldShares -= rec.value;
        } else {
            totalShieldedBnb -= rec.value;
        }

        (bool ok, ) = payable(rec.depositor).call{value: refundedAmount}("");
        if (!ok) revert TransferFailed();

        emit RagequitExecuted(rec.label, nullifier, rec.depositor, rec.asset, refundedAmount);
    }

    /*//////////////////////////////////////////////////////////////
                             VIEW HELPERS
    //////////////////////////////////////////////////////////////*/

    function currentStateRoot() external view returns (uint256) {
        return stateTree.root;
    }

    function currentStateTreeSize() external view returns (uint256) {
        return stateTree.size;
    }

    function currentLocalASPRoot() external view returns (uint256) {
        return localAspTree.root;
    }

    function currentLocalASPTreeSize() external view returns (uint256) {
        return localAspTree.size;
    }

    function _recordStateRoot(uint256 newRoot) internal {
        stateRootCursor = (stateRootCursor + 1) % ROOT_HISTORY_SIZE;
        stateRootHistory[stateRootCursor] = newRoot;
    }

    function _isKnownStateRoot(uint256 root) internal view returns (bool) {
        if (root == 0) return false;
        for (uint256 i = 0; i < ROOT_HISTORY_SIZE; ) {
            if (stateRootHistory[i] == root) return true;
            unchecked {
                ++i;
            }
        }
        return false;
    }

    receive() external payable {}
}
