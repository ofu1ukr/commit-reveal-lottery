// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title LotteryStats
/// @notice Pure helpers for reasoning about commit-reveal lottery windows.
/// @dev Compiles standalone with solc >=0.8.20; carries no state and makes no calls.
library LotteryStats {
    /// @notice Phase index for the commit stage.
    uint8 internal constant PHASE_COMMIT = 0;

    /// @notice Phase index for the reveal stage.
    uint8 internal constant PHASE_REVEAL = 1;

    /// @notice Phase index for the settled stage.
    uint8 internal constant PHASE_SETTLED = 2;

    /// @notice Seconds left before a deadline, clamped at zero.
    function secondsRemaining(uint256 nowTs, uint256 deadline) internal pure returns (uint256) {
        if (nowTs >= deadline) return 0;
        return deadline - nowTs;
    }

    /// @notice Maps a timestamp onto the phase index used by off-chain tooling.
    function phaseAt(uint256 nowTs, uint256 commitDeadline, uint256 revealDeadline) internal pure returns (uint8) {
        if (nowTs < commitDeadline) return PHASE_COMMIT;
        if (nowTs < revealDeadline) return PHASE_REVEAL;
        return PHASE_SETTLED;
    }

    /// @notice Share of the reveal set, in basis points.
    function quorumBps(uint256 revealed, uint256 total) internal pure returns (uint256) {
        if (total == 0) return 0;
        if (revealed > total) revealed = total;
        return (revealed * 10_000) / total;
    }

    /// @notice Mixes one revealed seed into a running accumulator.
    function mixSeed(uint256 accumulator, uint256 seed, address player) internal pure returns (uint256) {
        return uint256(keccak256(abi.encode(accumulator, seed, player)));
    }

    /// @notice Rebuilds the commitment digest for a player and seed.
    function digest(uint256 seed, address player) internal pure returns (bytes32) {
        return keccak256(abi.encode(seed, player));
    }

    /// @notice Splits a pot into a winner share and a remainder, in basis points.
    function splitPot(uint256 pot, uint256 winnerBps) internal pure returns (uint256 winnerAmount, uint256 remainder) {
        if (winnerBps > 10_000) winnerBps = 10_000;
        winnerAmount = (pot * winnerBps) / 10_000;
        remainder = pot - winnerAmount;
    }
}
