// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Pausable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title PCTToken
 * @dev ERC20 token with limited minting by owner (or a minter role).
 * Total supply fixed at 1_000_000_000 * 1e18
 */
contract PCTToken is ERC20Pausable, Ownable {
    uint256 public constant INITIAL_SUPPLY = 1_000_000_000 * 1e18;
    bool public minted;

    event TokensMinted(address indexed to, uint256 amount);

    constructor() ERC20("ProConnect Token", "PCT") Ownable(msg.sender) {}

    /**
     * @dev Mint initial supply once to treasury/multisig
     */
    function mintInitial(address to) external onlyOwner {
        require(!minted, "already minted");
        _mint(to, INITIAL_SUPPLY);
        minted = true;
        emit TokensMinted(to, INITIAL_SUPPLY);
    }

    function burn(uint256 amount) external {
        _burn(_msgSender(), amount);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }
}
