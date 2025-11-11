// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title StakingVault
 * @dev Simple staking contract for PCTToken holders.
 */
contract StakingVault is Ownable, ReentrancyGuard {
    IERC20 public immutable token;
    uint256 public rewardRatePerSecond; // reward per token per second (scaled)
    uint256 public lastUpdateTime;
    uint256 public rewardPerTokenStored;

    struct Stake {
        uint256 amount;
        uint256 rewards;
        uint256 userRewardPerTokenPaid;
    }

    mapping(address => Stake) public stakes;
    uint256 public totalStaked;

    event Staked(address indexed user, uint256 amount);
    event Withdrawn(address indexed user, uint256 amount);
    event RewardClaimed(address indexed user, uint256 reward);
    event RewardRateUpdated(uint256 newRate);

    constructor(IERC20 _token) Ownable(msg.sender) {
        token = _token;
        lastUpdateTime = block.timestamp;
    }

    modifier updateReward(address account) {
        rewardPerTokenStored = rewardPerToken();
        lastUpdateTime = block.timestamp;
        if (account != address(0)) {
            stakes[account].rewards = earned(account);
            stakes[account].userRewardPerTokenPaid = rewardPerTokenStored;
        }
        _;
    }

    function setRewardRate(uint256 rate) external onlyOwner updateReward(address(0)) {
        rewardRatePerSecond = rate;
        emit RewardRateUpdated(rate);
    }

    function rewardPerToken() public view returns (uint256) {
        if (totalStaked == 0) return rewardPerTokenStored;
        return rewardPerTokenStored +
            ((block.timestamp - lastUpdateTime) * rewardRatePerSecond * 1e18 / totalStaked);
    }

    function earned(address account) public view returns (uint256) {
        Stake memory s = stakes[account];
        return ((s.amount * (rewardPerToken() - s.userRewardPerTokenPaid)) / 1e18) + s.rewards;
    }

    function stake(uint256 amount) external nonReentrant updateReward(msg.sender) {
        require(amount > 0, "cannot stake 0");
        totalStaked += amount;
        stakes[msg.sender].amount += amount;
        require(token.transferFrom(msg.sender, address(this), amount), "transfer failed");
        emit Staked(msg.sender, amount);
    }

    function withdraw(uint256 amount) public nonReentrant updateReward(msg.sender) {
        require(amount > 0, "cannot withdraw 0");
        require(stakes[msg.sender].amount >= amount, "insufficient stake");
        totalStaked -= amount;
        stakes[msg.sender].amount -= amount;
        require(token.transfer(msg.sender, amount), "transfer failed");
        emit Withdrawn(msg.sender, amount);
    }

    function claimReward() public nonReentrant updateReward(msg.sender) {
        uint256 reward = stakes[msg.sender].rewards;
        require(reward > 0, "no reward");
        stakes[msg.sender].rewards = 0;
        require(token.transfer(msg.sender, reward), "reward transfer failed");
        emit RewardClaimed(msg.sender, reward);
    }

    function exit() external {
        withdraw(stakes[msg.sender].amount);
        claimReward();
    }
}
