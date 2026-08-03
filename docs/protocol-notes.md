# Protocol notes

## Windows

The lottery is a function of timestamps. `commitDeadline` is fixed at
deployment as `block.timestamp + COMMIT_WINDOW`, and `revealDeadline` follows
`REVEAL_WINDOW` seconds later. Nothing in the contract can extend either
window, so the phase is reproducible off-chain from two numbers.

## Commitment binding

A commitment is `keccak256(abi.encode(seed, player))`. The player address sits
inside the digest, which stops a third party from replaying a revealed seed
under a different account. Seeds are `uint256`, so the pre-image space is wide
enough that a commitment cannot be brute-forced inside the commit window.

## Reveal incentives

Revealing is optional. A player that withholds a seed keeps their fee in the
pot but forfeits any chance of winning. Because the accumulator only mixes
revealed seeds, withholding does not bias the draw towards the withholder; it
only removes that player's own entropy contribution.

## Draw and claim

`draw` runs once the reveal window closes. It folds every revealed seed into an
accumulator seeded with `block.prevrandao`, takes the result modulo the player
count, and records the winner. `claim` pays the whole balance to that address
in a single transfer. When nobody revealed, the first slot is selected so the
pot is never stranded in the contract.

## Known limits

Validator influence over `block.prevrandao` is bounded but non-zero. With a
small reveal set the accumulator is cheap to grind, so this is a toy for
low-value pots rather than a production randomness source. The player cap of
128 keeps the draw loop inside one block.

## Test surface

`solc --bin --abi` on each file, then a local chain replay of commit, reveal,
draw, and claim. The view helpers exist so the replay can assert state without
reading storage slots directly.
