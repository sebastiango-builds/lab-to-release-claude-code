# ST-02b Snapshot of the previous release (ONLY for part 2 of a project)

<!-- Hand step (no AI). The files of this step are in this folder. -->

## Instructions

- Skip this for a first release.
- Run from `02b_previous-release-snapshot/` (the same commands are in `ST-02b_...md`). `<repo>` = the full path of your `repo-tmp-clone` from ST-00:
  1. export the previous tag without `.git` (`<tmp>` is any empty temp folder outside the repo): `mkdir -p <tmp>/prev` and then `git -C <repo> archive <prev-tag> --prefix=prev/ | tar -x -C <tmp>`
  2. `STD-check-secrets.sh <tmp>/prev --policy keep` (add `--terms ../../00_shared/real-names.txt` if real names must not go into the chat) and fix every finding. `--policy keep` because D-03 is not decided yet at this step: only real secrets and personal data count, infrastructure data is accepted
  3. `STD-collect-snapshot.sh <tmp>/prev -o S01_previous-release-snapshot.txt`
- Done when: `S01` exists (`S01a`, `S01b` if split) and check-secrets was clean.

## Copy area

Replace every `<...>` first (see project-info). Run from the folder named in the instructions.

```bash
mkdir -p <tmp>/prev
git -C <repo> archive <prev-tag> --prefix=prev/ | tar -x -C <tmp>
STD-check-secrets.sh <tmp>/prev --policy keep
STD-collect-snapshot.sh <tmp>/prev -o S01_previous-release-snapshot.txt
```
