// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// @title IPrivacyPoolsV2
/// @notice Minimal ABI-exact interfaces matching the live 0xbow Privacy Pools v2 deployment on BNB Chain (Chain ID 56).
/// @dev Verified live at BSC Mainnet block 141,756,663:
///      PoolVault:        0x0Eb42804BF897662aF851370eaeAdcDBEC1b97ed (UUPS Proxy)
///      Entrypoint:       0xca1e072236D231130059eeA6Bfceb7F4e9a1F0C3 (UUPS Proxy)
///      Keystore:         0x6E463391c79b7e1A88eF26E0B023f9A6C9938a71 (UUPS Proxy)
///      ASPRegistry:      0x259C0BEa1d783c202509BD3b2688d23b8AEf58B0 (UUPS Proxy)
///      AccessRouter:     0x40a6bC296D87f71Ab31Ca3Bfb50513441fBD5160
///      PrivacyPoolRelay: 0x01a8Fa4dbb60187aD8d3c3d08E7Fb8C14198A461
///      RelaySwaps:       0xd0395c08DD8eA7671a7A65bDca8E473e8E8260a8

interface IASPRegistryV2 {
    struct AssociationSetData {
        uint256 root;
        bytes ipfsCID;
    }

    function associationSets(uint256 _index) external view returns (AssociationSetData memory);
    function latestASPRoot() external view returns (uint256);
    function latestIPFSCID() external view returns (bytes memory);
}

interface IKeystoreV2 {
    function currentRoot() external view returns (uint256);
    function keystoreRootLiveness() external view returns (uint256);
    function maxKeystoreTreeSize() external view returns (uint256);
    function isKnownRoot(uint256 _root) external view returns (bool);
    function nullifyingKeys(address _account) external view returns (uint256);
    function viewingKeys(address _account) external view returns (bytes32);
}

interface IPoolVaultV2 {
    function aspRegistry() external view returns (address);
    function keystore() external view returns (address);
    function depositVerifier() external view returns (address);
    function ragequitVerifier() external view returns (address);
    function maxStateTreeSize() external view returns (uint256);
    function paused() external view returns (bool);
    function spentNullifiers(uint256 _nullifierHash) external view returns (uint256);
    function commitments(uint256 _commitmentHash) external view returns (uint256);
}

interface IEntrypointV2 {
    struct AssetConfig {
        bool enabled;
        uint256 minAmount;
        uint256 vettingFeeBPS;
        uint256 maxRelayFee;
    }

    function poolVault() external view returns (address);
    function assets(address _asset) external view returns (AssetConfig memory);
}
