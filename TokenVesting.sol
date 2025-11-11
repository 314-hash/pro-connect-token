// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title TokenVesting
 * @dev Linear token vesting contract for PCTToken.
 */
contract TokenVesting is Ownable {
    IERC20 public immutable token;

    struct Grant {
        uint256 totalAmount;
        uint256 start;      // vesting start timestamp
        uint256 cliff;      // cliff timestamp
        uint256 duration;   // total vesting period (seconds)
        uint256 released;   // amount already released
        bool revoked;
    }

    mapping(address => Grant) public grants;

    event GrantAdded(address indexed beneficiary, uint256 amount, uint256 start, uint256 cliff, uint256 duration);
    event GrantRevoked(address indexed beneficiary, uint256 unreleased);
    event Released(address indexed beneficiary, uint256 amount);

    constructor(IERC20 _token) Ownable(msg.sender) {
        token = _token;
    }

    function addGrant(
        address beneficiary,
        uint256 amount,
        uint256 start,
        uint256 cliffDuration,
        uint256 duration
    ) external onlyOwner {
        require(beneficiary != address(0), "zero beneficiary");
        require(grants[beneficiary].totalAmount == 0, "already has grant");
        require(duration > 0, "duration=0");
        require(amount > 0, "amount=0");

        uint256 cliff = start + cliffDuration;
        grants[beneficiary] = Grant(amount, start, cliff, duration, 0, false);
        emit GrantAdded(beneficiary, amount, start, cliff, duration);
    }

    function releasableAmount(address beneficiary) public view returns (uint256) {
        Grant memory g = grants[beneficiary];
        if (g.totalAmount == 0 || g.revoked) return 0;
        if (block.timestamp < g.cliff) return 0;

        uint256 elapsed = block.timestamp - g.start;
        if (elapsed >= g.duration) {
            return g.totalAmount - g.released;
        } else {
            uint256 vested = (g.totalAmount * elapsed) / g.duration;
            return vested - g.released;
        }
    }

    function release() external {
        uint256 amount = releasableAmount(msg.sender);
        require(amount > 0, "no releasable");

        grants[msg.sender].released += amount;
        require(token.transfer(msg.sender, amount), "transfer failed");

        emit Released(msg.sender, amount);
    }

    /**
     * @dev Revoke a grant. Remaining unreleased tokens go back to owner (timelock/multisig).
     */
    function revoke(address beneficiary) external onlyOwner {
        Grant storage g = grants[beneficiary];
        require(g.totalAmount > 0, "no grant");
        require(!g.revoked, "already revoked");

        uint256 unreleased = 0;
        if (g.released < g.totalAmount) {
            unreleased = g.totalAmount - g.released;
        }
        g.revoked = true;

        if (unreleased > 0) {
            require(token.transfer(owner(), unreleased), "reclaim failed");
        }

        emit GrantRevoked(beneficiary, unreleased);
    }

    function emergencyWithdraw(address to, uint256 amount) external onlyOwner {
        require(token.transfer(to, amount), "transfer failed");
    }
}
