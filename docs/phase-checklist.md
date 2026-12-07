# Phase checklist

## Before the commit deadline

- Confirm `phase()` still returns `Commit` and `windowStatus()` reports the
  remaining seconds.
- Publish the entry fee that `setEntryFee` will leave in place for the round.
- Tell players to keep their seed offline until the reveal window opens.

## Between commit and reveal

- Do not call `setEntryFee`; the modifier rejects it outside the commit phase.
- Snapshot `playerCount()` and `commitmentsOf(accounts)` for the audit trail.

## During the reveal window

- Publish each seed only after the player has sent `reveal(seed)`.
- Watch `quorumBps()`; a very low quorum means a small entropy set.
- Re-run `hashCommitment(player, seed)` if a reveal reverts with
  `CommitmentMismatch`.

## After the reveal deadline

- Call `draw()` once; a second call reverts with `AlreadySettled`.
- Verify `winner()` and `winningSeed()` against the accumulator replay.
- The winner calls `claim()`; a second call reverts with `AlreadyClaimed`.
