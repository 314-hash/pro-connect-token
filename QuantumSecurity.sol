// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

/*
  QuantumSecurity.sol
  Purpose:
  - Provides a framework for integrating Post-Quantum Cryptography (PQC) verification.
  - Supports both on-chain verifiers and off-chain attestations using ECDSA signatures.
*/

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import { MessageHashUtils } from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";

interface IPQCVerifier {
    function verify(
        bytes calldata pubKey,
        bytes calldata message,
        bytes calldata signature
    ) external view returns (bool valid);
}

contract QuantumSecurity is Ownable {
    using ECDSA for bytes32;

    // PQ public keys
    mapping(bytes32 => bytes) public pqPublicKeys;

    // Trusted attestors (ECDSA keys)
    mapping(address => bool) public attestors;

    struct VerificationRecord {
        bool verified;
        address attestor;
        uint256 timestamp;
        bytes attestation;
    }

    mapping(bytes32 => VerificationRecord) public verificationRecords;

    IPQCVerifier public pqcVerifier;

    event PQPublicKeyRegistered(bytes32 indexed keyId, address indexed registrant);
    event PQPublicKeyRemoved(bytes32 indexed keyId, address indexed remover);
    event AttestorToggled(address indexed attestor, bool enabled);
    event PQCVerifierSet(address indexed verifier);
    event VerifiedByAttestation(bytes32 indexed dataHash, address indexed attestor);
    event VerificationRevoked(bytes32 indexed dataHash, address indexed revokedBy);

    // ✅ Pass msg.sender to Ownable constructor (required in OZ v5)
    constructor(address[] memory initialAttestors) Ownable(msg.sender) {
        for (uint256 i = 0; i < initialAttestors.length; i++) {
            attestors[initialAttestors[i]] = true;
            emit AttestorToggled(initialAttestors[i], true);
        }
    }

    // -----------------------
    // Admin
    // -----------------------

    function registerPQPublicKey(bytes32 keyId, bytes calldata pubKey) external onlyOwner {
        pqPublicKeys[keyId] = pubKey;
        emit PQPublicKeyRegistered(keyId, msg.sender);
    }

    function removePQPublicKey(bytes32 keyId) external onlyOwner {
        delete pqPublicKeys[keyId];
        emit PQPublicKeyRemoved(keyId, msg.sender);
    }

    function toggleAttestor(address attestorAddress, bool enabled) external onlyOwner {
        attestors[attestorAddress] = enabled;
        emit AttestorToggled(attestorAddress, enabled);
    }

    function setPQCVerifier(address verifier) external onlyOwner {
        pqcVerifier = IPQCVerifier(verifier);
        emit PQCVerifierSet(verifier);
    }

    // -----------------------
    // Verification Flows
    // -----------------------

    function verifyOnChain(
        bytes32 keyId,
        bytes calldata message,
        bytes calldata signature
    ) external view returns (bool valid) {
        address verifierAddr = address(pqcVerifier);
        require(verifierAddr != address(0), "pqc verifier not set");
        bytes memory pubKey = pqPublicKeys[keyId];
        require(pubKey.length != 0, "pubkey not found");
        valid = pqcVerifier.verify(pubKey, message, signature);
    }

    function verifyWithAttestation(
        bytes32 dataHash,
        bytes32 keyId,
        bytes calldata pqSignature,
        bytes calldata attestorSignature
    ) external {
        bytes32 pqSigHash = keccak256(pqSignature);
        bytes32 signedPayload = keccak256(abi.encodePacked(dataHash, keyId, pqSigHash));

        // ✅ FIX: use MessageHashUtils (OZ v5)
        bytes32 ethMessageHash = MessageHashUtils.toEthSignedMessageHash(signedPayload);
        address signer = ECDSA.recover(ethMessageHash, attestorSignature);

        require(attestors[signer], "attestor not trusted");
        require(pqPublicKeys[keyId].length != 0, "pubkey not registered");

        verificationRecords[dataHash] = VerificationRecord({
            verified: true,
            attestor: signer,
            timestamp: block.timestamp,
            attestation: attestorSignature
        });

        emit VerifiedByAttestation(dataHash, signer);
    }

    function revokeVerification(bytes32 dataHash) external onlyOwner {
        require(verificationRecords[dataHash].verified, "not verified");
        delete verificationRecords[dataHash];
        emit VerificationRevoked(dataHash, msg.sender);
    }

    // -----------------------
    // View Helpers
    // -----------------------

    function isVerified(bytes32 dataHash) external view returns (bool) {
        return verificationRecords[dataHash].verified;
    }

    function getVerificationRecord(bytes32 dataHash)
        external
        view
        returns (VerificationRecord memory)
    {
        return verificationRecords[dataHash];
    }
}
