// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title CommitRevealLottery
/// @notice Fixed-window lottery with a sealed commit phase and an open reveal phase.
/// @dev Self-contained for solc >=0.8.20: no imports and no external calls apart
///      from the final payout. Randomness is derived from the revealed seeds mixed
///      with block.prevrandao, so it is only as strong as the reveal set.
contract CommitRevealLottery {
    /// @notice Lifecycle stage of the lottery.
    /// @dev Derived from timestamps on every read so it cannot drift from storage.
    enum Phase {
        Commit,
        Reveal,
        Settled
    }

    /// @notice Emitted when a player seals an entry.
    event Committed(address indexed player, bytes32 commitment, uint256 slot);

    /// @notice Emitted when a player opens a sealed entry.
    event Revealed(address indexed player, uint256 seed);

    /// @notice Emitted once the winner has been drawn.
    event Settled(address indexed winner, uint256 seed, uint256 pot);

    /// @notice Emitted when the owner adjusts the entry price.
    event EntryFeeChanged(uint256 previousFee, uint256 nextFee);

    /// @notice Emitted when the pot is paid out.
    event Claimed(address indexed winner, uint256 amount);

    error WrongPhase(Phase current, Phase expected);
    error ZeroCommitment();
    error AlreadyCommitted(address player);
    error NotCommitted(address player);
    error AlreadyRevealed(address player);
    error CommitmentMismatch(address player);
    error CapacityReached(uint256 capacity);
    error FeeMismatch(uint256 expected, uint256 received);
    error FeeOutOfBounds(uint256 fee);
    error NotOwner(address caller);
    error NotWinner(address caller);
    error NoPlayers();
    error AlreadySettled();
    error AlreadyClaimed();
    error TransferFailed(address to, uint256 amount);
    error IndexOutOfBounds(uint256 index);

    /// @notice Smallest accepted entry fee (0.0001 ether).
    uint256 public constant MIN_ENTRY_FEE = 1e14;

    /// @notice Largest accepted entry fee (1 ether).
    uint256 public constant MAX_ENTRY_FEE = 1 ether;

    /// @notice Hard cap on the player list.
    uint256 public constant MAX_PLAYERS = 128;

    /// @notice Length of the commit phase in seconds.
    uint256 public constant COMMIT_WINDOW = 3 days;

    /// @notice Length of the reveal phase in seconds.
    uint256 public constant REVEAL_WINDOW = 2 days;

    /// @notice Deployer allowed to tune the entry price during the commit phase.
    address public immutable owner;

    /// @notice Timestamp at which the commit phase closes.
    uint256 public immutable commitDeadline;

    /// @notice Timestamp at which the reveal phase closes.
    uint256 public immutable revealDeadline;

    /// @notice Current price of one entry, in wei.
    uint256 public entryFee;

    address private _winner;
    uint256 private _winningSeed;
    bool private _claimed;

    address[] private _players;
    mapping(address => bytes32) private _commitments;
    mapping(address => uint256) private _seeds;
    mapping(address => bool) private _revealed;

    /// @notice Restricts a call to the deployer.
    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner(msg.sender);
        _;
    }

    /// @notice Restricts a call to one lifecycle stage.
    modifier atPhase(Phase expected) {
        Phase current = phase();
        if (current != expected) revert WrongPhase(current, expected);
        _;
    }

    /// @param initialEntryFee Price of one entry in wei, inside the configured bounds.
    constructor(uint256 initialEntryFee) {
        if (initialEntryFee < MIN_ENTRY_FEE || initialEntryFee > MAX_ENTRY_FEE) {
            revert FeeOutOfBounds(initialEntryFee);
        }
        owner = msg.sender;
        entryFee = initialEntryFee;
        commitDeadline = block.timestamp + COMMIT_WINDOW;
        revealDeadline = commitDeadline + REVEAL_WINDOW;
    }

    /// @notice Seals one entry for the caller.
    /// @param commitment keccak256(abi.encode(seed, msg.sender)) over a secret seed.
    function commit(bytes32 commitment) external payable atPhase(Phase.Commit) {
        if (commitment == bytes32(0)) revert ZeroCommitment();
        if (_commitments[msg.sender] != bytes32(0)) revert AlreadyCommitted(msg.sender);
        if (_players.length >= MAX_PLAYERS) revert CapacityReached(MAX_PLAYERS);
        if (msg.value != entryFee) revert FeeMismatch(entryFee, msg.value);
        _commitments[msg.sender] = commitment;
        _players.push(msg.sender);
        emit Committed(msg.sender, commitment, _players.length - 1);
    }

    /// @notice Opens a sealed entry by supplying the pre-image seed.
    /// @param seed Secret value chosen before the commit phase closed.
    function reveal(uint256 seed) external atPhase(Phase.Reveal) {
        bytes32 commitment = _commitments[msg.sender];
        if (commitment == bytes32(0)) revert NotCommitted(msg.sender);
        if (_revealed[msg.sender]) revert AlreadyRevealed(msg.sender);
        if (hashCommitment(msg.sender, seed) != commitment) revert CommitmentMismatch(msg.sender);
        _revealed[msg.sender] = true;
        _seeds[msg.sender] = seed;
        emit Revealed(msg.sender, seed);
    }

    /// @notice Draws the winner from the revealed seeds.
    /// @dev Falls back to the first slot when nobody revealed, so the pot is never stranded.
    function draw() external atPhase(Phase.Settled) {
        if (_players.length == 0) revert NoPlayers();
        if (_winner != address(0)) revert AlreadySettled();
        uint256 accumulator = block.prevrandao;
        uint256 count = 0;
        for (uint256 i = 0; i < _players.length; i++) {
            address player = _players[i];
            if (_revealed[player]) {
                accumulator = uint256(keccak256(abi.encode(accumulator, _seeds[player], player)));
                count += 1;
            }
        }
        address selected = _players[accumulator % _players.length];
        if (count == 0) {
            selected = _players[0];
        }
        _winner = selected;
        _winningSeed = accumulator;
        emit Settled(selected, accumulator, address(this).balance);
    }

    /// @notice Pays the whole pot to the drawn winner.
    function claim() external {
        address selected = _winner;
        if (selected == address(0)) revert WrongPhase(phase(), Phase.Settled);
        if (msg.sender != selected) revert NotWinner(msg.sender);
        if (_claimed) revert AlreadyClaimed();
        _claimed = true;
        uint256 amount = address(this).balance;
        (bool ok, ) = payable(selected).call{value: amount}("");
        if (!ok) revert TransferFailed(selected, amount);
        emit Claimed(selected, amount);
    }

    /// @notice Adjusts the entry price while the commit phase is open.
    /// @param nextFee New price in wei, inside the configured bounds.
    function setEntryFee(uint256 nextFee) external onlyOwner atPhase(Phase.Commit) {
        if (nextFee < MIN_ENTRY_FEE || nextFee > MAX_ENTRY_FEE) revert FeeOutOfBounds(nextFee);
        emit EntryFeeChanged(entryFee, nextFee);
        entryFee = nextFee;
    }

    /// @notice Current lifecycle stage derived from timestamps.
    function phase() public view returns (Phase) {
        if (block.timestamp < commitDeadline) return Phase.Commit;
        if (block.timestamp < revealDeadline) return Phase.Reveal;
        return Phase.Settled;
    }

    /// @notice Commitment digest expected from a player for a given seed.
    function hashCommitment(address player, uint256 seed) public pure returns (bytes32) {
        return keccak256(abi.encode(seed, player));
    }

    /// @notice Number of sealed entries.
    function playerCount() external view returns (uint256) {
        return _players.length;
    }

    /// @notice Player address at a slot index.
    function playerAt(uint256 index) external view returns (address) {
        if (index >= _players.length) revert IndexOutOfBounds(index);
        return _players[index];
    }

    /// @notice Sealed commitment for a player, zero when absent.
    function commitmentOf(address player) external view returns (bytes32) {
        return _commitments[player];
    }

    /// @notice Whether a player has opened the sealed entry.
    function isRevealed(address player) external view returns (bool) {
        return _revealed[player];
    }

    /// @notice Number of players that opened their entry.
    function revealedCount() public view returns (uint256) {
        uint256 count = 0;
        for (uint256 i = 0; i < _players.length; i++) {
            if (_revealed[_players[i]]) count += 1;
        }
        return count;
    }

    /// @notice Current pot held by the contract, in wei.
    function pot() external view returns (uint256) {
        return address(this).balance;
    }

    /// @notice Winner address, zero before the draw.
    function winner() external view returns (address) {
        return _winner;
    }

    /// @notice Seed mixed into the draw, zero before the draw.
    function winningSeed() external view returns (uint256) {
        return _winningSeed;
    }

    /// @notice Revealed seed of a player, zero when not revealed.
    function seedOf(address player) external view returns (uint256) {
        if (!_revealed[player]) return 0;
        return _seeds[player];
    }

    /// @notice Window summary for dashboards and off-chain schedulers.
    /// @return current Phase at the latest block.
    /// @return commitEndsIn Seconds until the commit phase closes.
    /// @return revealEndsIn Seconds until the reveal phase closes.
    function windowStatus() external view returns (Phase current, uint256 commitEndsIn, uint256 revealEndsIn) {
        current = phase();
        commitEndsIn = commitDeadline > block.timestamp ? commitDeadline - block.timestamp : 0;
        revealEndsIn = revealDeadline > block.timestamp ? revealDeadline - block.timestamp : 0;
    }

    /// @notice Batch view over the sealed commitments of several accounts.
    /// @param accounts Addresses to inspect in one call.
    /// @return out Commitments aligned with the input order.
    function commitmentsOf(address[] calldata accounts) external view returns (bytes32[] memory out) {
        out = new bytes32[](accounts.length);
        for (uint256 i = 0; i < accounts.length; i++) {
            out[i] = _commitments[accounts[i]];
        }
    }

    /// @notice Share of the player list that opened an entry, in basis points.
    function quorumBps() external view returns (uint256) {
        uint256 total = _players.length;
        if (total == 0) return 0;
        return (revealedCount() * 10_000) / total;
    }
}
