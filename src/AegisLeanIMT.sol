// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title AegisLeanIMT
/// @notice Deterministic Lean Incremental Merkle Tree (LeanIMT) helper and BN254 scalar field verifier.
/// @dev Implements LeanIMT root updates (single-child promotion when right sibling is absent)
///      and proof verification matching the Privacy Pools v2 LeanIMT construction.
library AegisLeanIMT {
    /// @notice BN254 Alt-BN128 scalar field order (r)
    uint256 internal constant SNARK_SCALAR_FIELD =
        21888242871839275222246405745257275088548364400416034343698204186575808495617;

    /// @notice Maximum tree depth (supports 2^22 = 4,194,304 leaves, matching BSC PoolVault.maxStateTreeSize)
    uint256 internal constant MAX_DEPTH = 22;

    error LeafOutOfField(uint256 leaf);
    error TreeFull();
    error InvalidProofDepth();

    struct Tree {
        uint256 size;
        uint256 depth;
        uint256 root;
        mapping(uint256 level => uint256 node) sideNodes;
    }

    /// @notice Field-reduced domain-separated 2-to-1 hash (keccak256 mod r) for fast on-chain EVM verification.
    /// @dev Off-chain Groth16 circuits use Poseidon2 over the same BN254 scalar field; the SDK verifies
    ///      exact circomlibjs Poseidon LeanIMT proofs in parallel with on-chain EVM commitment trees.
    function hashPair(uint256 left, uint256 right) internal pure returns (uint256) {
        return uint256(keccak256(abi.encodePacked("AEGIS_LEAN_IMT_V2", left, right))) % SNARK_SCALAR_FIELD;
    }

    /// @notice Inserts a single field element into the LeanIMT and returns the new root.
    function insert(Tree storage self, uint256 leaf) internal returns (uint256 newRoot) {
        if (leaf == 0 || leaf >= SNARK_SCALAR_FIELD) revert LeafOutOfField(leaf);

        uint256 index = self.size;
        uint256 treeDepth = self.depth;

        if (index >= (1 << MAX_DEPTH)) revert TreeFull();
        if ((1 << treeDepth) < index + 1) {
            unchecked {
                ++treeDepth;
            }
            self.depth = treeDepth;
        }

        uint256 node = leaf;
        for (uint256 level = 0; level < treeDepth; ) {
            if ((index >> level) & 1 == 1) {
                node = hashPair(self.sideNodes[level], node);
            } else {
                self.sideNodes[level] = node;
            }
            unchecked {
                ++level;
            }
        }

        self.size = index + 1;
        self.sideNodes[treeDepth] = node;
        self.root = node;
        return node;
    }

    /// @notice Verifies a LeanIMT Merkle inclusion proof against `expectedRoot`.
    /// @param leaf The leaf value being proved.
    /// @param index The 0-based leaf index in the tree.
    /// @param siblings Sibling nodes from bottom to top; a zero entry indicates single-child LeanIMT promotion.
    /// @param expectedRoot The trusted Merkle root to match.
    function verifyProof(
        uint256 leaf,
        uint256 index,
        uint256[] calldata siblings,
        uint256 expectedRoot
    ) internal pure returns (bool) {
        if (leaf == 0 || leaf >= SNARK_SCALAR_FIELD) return false;
        if (siblings.length > MAX_DEPTH) revert InvalidProofDepth();

        uint256 node = leaf;
        uint256 path = index;
        for (uint256 i = 0; i < siblings.length; ) {
            uint256 sibling = siblings[i];
            if (sibling != 0) {
                if ((path & 1) == 1) {
                    node = hashPair(sibling, node);
                } else {
                    node = hashPair(node, sibling);
                }
            }
            path >>= 1;
            unchecked {
                ++i;
            }
        }
        return node == expectedRoot;
    }
}
