# commit-reveal-lottery

Fixed-window commit-reveal lottery: entries are sealed with
`keccak256(abi.encode(seed, player))` during the commit phase, opened during
the reveal phase, and the pot is drawn from the revealed seeds mixed with
`block.prevrandao`. The contract has no imports and no dependencies, so it
compiles standalone with `solc >=0.8.20`.

```
solc --bin --abi contracts/CommitRevealLottery.sol
```
