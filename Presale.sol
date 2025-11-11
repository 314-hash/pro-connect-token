// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/**
 * @title Presale
 * @notice Multi-chain presale contract for ETH / MATIC / OP / BNB / opBNB.
 * - Detects active chain (block.chainid)
 * - Supports whitelist
 * - Soft cap / Hard cap system with refund if soft cap not reached
 * - Emits chain info in each Bought event
 */

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract Presale is Ownable, ReentrancyGuard {
    IERC20 public immutable token;          // Token being sold
    address public treasury;                // Receiver of raised funds
    uint256 public tokensPerNative;         // Tokens per 1 ETH/MATIC/etc.
    uint256 public startTime;
    uint256 public endTime;
    uint256 public softCapNative;           // Minimum goal
    uint256 public hardCapNative;           // Maximum raise
    uint256 public raisedNative;
    uint256 public soldTokens;
    bool public finalized;
    bool public softCapReached;

    mapping(address => bool) public whitelist;
    mapping(address => uint256) public contributions;

    uint256 public maxPerWalletNative;
    string public chainName; // Detected chain label

    event Whitelisted(address indexed who, bool ok);
    event Bought(address indexed buyer, uint256 nativeAmount, uint256 tokenAmount, string chain);
    event Finalized(bool success);
    event Refunded(address indexed buyer, uint256 amount);

    // ✅ Proper Ownable(msg.sender)
    constructor(
        IERC20 _token,
        address _treasury,
        uint256 _tokensPerNative,
        uint256 _startTime,
        uint256 _endTime,
        uint256 _softCapNative,
        uint256 _hardCapNative,
        uint256 _maxPerWalletNative
    ) Ownable(msg.sender) {
        require(address(_token) != address(0), "presale: zero token");
        require(_treasury != address(0), "presale: zero treasury");
        require(_startTime < _endTime, "presale: invalid time");

        token = _token;
        treasury = _treasury;
        tokensPerNative = _tokensPerNative;
        startTime = _startTime;
        endTime = _endTime;
        softCapNative = _softCapNative;
        hardCapNative = _hardCapNative;
        maxPerWalletNative = _maxPerWalletNative;

        chainName = _detectChain(); // auto-detect network
    }

    modifier onlyWhileOpen() {
        require(block.timestamp >= startTime && block.timestamp <= endTime && !finalized, "presale: closed");
        _;
    }

    // --- Whitelist Management ---
    function setWhitelist(address user, bool ok) external onlyOwner {
        whitelist[user] = ok;
        emit Whitelisted(user, ok);
    }

    function batchWhitelist(address[] calldata users, bool ok) external onlyOwner {
        for (uint256 i = 0; i < users.length; i++) {
            whitelist[users[i]] = ok;
            emit Whitelisted(users[i], ok);
        }
    }

    // --- Buy Function ---
    receive() external payable {
        buy();
    }

    function buy() public payable nonReentrant onlyWhileOpen {
        require(whitelist[msg.sender], "presale: not whitelisted");
        require(msg.value > 0, "presale: zero amount");

        uint256 newContribution = contributions[msg.sender] + msg.value;
        require(newContribution <= maxPerWalletNative, "presale: wallet limit");
        require(raisedNative + msg.value <= hardCapNative, "presale: hard cap reached");

        contributions[msg.sender] = newContribution;
        raisedNative += msg.value;

        uint256 tokenAmount = msg.value * tokensPerNative;
        soldTokens += tokenAmount;

        emit Bought(msg.sender, msg.value, tokenAmount, chainName);
    }

    // --- Finalization ---
    function finalize() external onlyOwner {
        require(!finalized, "presale: already finalized");
        require(block.timestamp > endTime || raisedNative >= hardCapNative, "presale: not ended");

        if (raisedNative >= softCapNative) {
            softCapReached = true;
            (bool ok, ) = payable(treasury).call{value: address(this).balance}("");
            require(ok, "presale: transfer failed");
        } else {
            softCapReached = false; // allow refunds
        }

        finalized = true;
        emit Finalized(softCapReached);
    }

    // --- Token Claim ---
    function claimTokens() external nonReentrant {
        require(finalized, "presale: not finalized");
        require(softCapReached, "presale: unsuccessful");
        uint256 contributed = contributions[msg.sender];
        require(contributed > 0, "presale: no contribution");

        uint256 tokenAmount = contributed * tokensPerNative;
        contributions[msg.sender] = 0;

        require(token.transfer(msg.sender, tokenAmount), "presale: token transfer failed");
    }

    // --- Refunds ---
    function claimRefund() external nonReentrant {
        require(finalized, "presale: not finalized");
        require(!softCapReached, "presale: success");
        uint256 contributed = contributions[msg.sender];
        require(contributed > 0, "presale: no contribution");

        contributions[msg.sender] = 0;
        (bool ok, ) = payable(msg.sender).call{value: contributed}("");
        require(ok, "presale: refund failed");

        emit Refunded(msg.sender, contributed);
    }

    // --- Admin Controls ---
    function setTokensPerNative(uint256 _tokensPerNative) external onlyOwner {
        require(block.timestamp < startTime, "presale: started");
        tokensPerNative = _tokensPerNative;
    }

    function setCaps(uint256 _softCap, uint256 _hardCap, uint256 _maxPerWalletNative) external onlyOwner {
        require(block.timestamp < startTime, "presale: started");
        softCapNative = _softCap;
        hardCapNative = _hardCap;
        maxPerWalletNative = _maxPerWalletNative;
    }

    function emergencyWithdrawTokens(address to, uint256 amount) external onlyOwner {
        require(token.transfer(to, amount), "presale: transfer failed");
    }

    function updateTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "presale: zero address");
        treasury = _treasury;
    }

    // --- Chain Detection ---
    function _detectChain() internal view returns (string memory) {
        uint256 cid = block.chainid;
        if (cid == 1) return "Ethereum Mainnet";
        if (cid == 5) return "Goerli Testnet";
        if (cid == 11155111) return "Sepolia Testnet";
        if (cid == 137) return "Polygon Mainnet";
        if (cid == 80001) return "Polygon Mumbai";
        if (cid == 10) return "Optimism Mainnet";
        if (cid == 420) return "Optimism Goerli";
        if (cid == 56) return "BNB Chain Mainnet";
        if (cid == 97) return "BNB Chain Testnet";
        if (cid == 204) return "opBNB Mainnet";
        if (cid == 5611) return "opBNB Testnet";
        if (cid == 8453) return "Base Mainnet";
        return string(abi.encodePacked("Unknown (", _uintToString(cid), ")"));
    }

    function _uintToString(uint256 v) internal pure returns (string memory str) {
        if (v == 0) return "0";
        uint256 j = v;
        uint256 length;
        while (j != 0) {
            length++;
            j /= 10;
        }
        bytes memory bstr = new bytes(length);
        uint256 k = length;
        while (v != 0) {
            k--;
            bstr[k] = bytes1(uint8(48 + v % 10));
            v /= 10;
        }
        str = string(bstr);
    }
}
