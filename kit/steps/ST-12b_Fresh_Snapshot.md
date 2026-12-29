# ST-12b Fresh snapshot of PRE/

<!-- LOKAL step: you may start the local script. -->

## Instructions

- Folder: `10_full-recheck/`.
- Make a new snapshot of `PRE/` as it is now (after the review, the fixes and the pretests). `A16` is outdated from now on, only the newest snapshot counts.
- Done when: `B12x_snapshot-current.txt` exists and is not empty.

## Copy area

```bash
STD-collect-snapshot.sh ../../PRE -o B12x_snapshot-current.txt
```
