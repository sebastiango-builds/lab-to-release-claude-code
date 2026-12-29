# project-info

The project facts, filled in once. Fill in the `<...>` fields once and remove the angle brackets `<` `>` when you replace a field. Where you are in the workflow is not here, it is in `CTX-navigator/progress.md`. The file lives in `00_shared/project-info.md` and every session reads it at the start.
Do not write secrets, passwords or real customer names here.

## Project

- Project code: <short code, e.g. up>
- Existing repo: <repo name>
- Previous branch: <branch name / to be decided>
- Previous tag: <tag / none for a first release>
- Target repo for the run: staging (always: a private repo of a second account with the same content up to the previous tag; the real repo gets the replay of the cards at the end, ST-21)
- Staging repo URL: <url>
- Default branch: main (always; an empty repo gets it with the first push)
- Project part: <first release (no S01) / part 2 with a previous release (S01 needed)>
- Hosts: <host1, host2, host3>
- Hypervisor: Proxmox, VMIDs <111 112 113 114 115>
- Evidence topics: <topic1, topic2, topic3>

## Decisions (proposals until ST-03 has confirmed them in A08; A08 wins)

- D-01 release name: <name or "not decided yet">
- D-02 tag: SemVer with `v`, next tag <e.g. v1.0.0 or "not decided yet">
- D-03 infrastructure data policy: <docs (mask or replace) / keep / not decided yet>
- D-04 merge strategy: merge commit, no squash
- D-05 project code and commit form: <code>, `type(<code>): topic + what`

## My setup

- Shell: bash on <Linux / WSL>
- Toolbox on my PATH: <yes / no>
- Local clone of the existing repo with tags: <yes / no, path>
- Reply language: <English / German>
