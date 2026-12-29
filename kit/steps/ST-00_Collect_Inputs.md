# ST-00 Collect the inputs (once, no AI)

<!-- You put in the logs and A04. The session checks everything, fetches A01 itself (read-only) and closes the step when all is there. -->

## Instructions

All paths are inside the working folder (the folder that holds `CTX-A_planning`). The step file with the same text is `CTX-A_planning/00_inputs/ST-00_Collect_Inputs.md`.
1. Copy your template folder, rename it to the project, or run `bash _archive/build-project-structure.sh` from the project root (set `HOSTS`, `TOPICS`, `WITH_PREVIOUS` first). It also puts the step files (`ST-*.md`), prompts, guides and STD scripts into the step folders.
2. Put the inputs into `CTX-A_planning/00_inputs/`. The empty files there are placeholders, replace them:
   - `A00_run2-logs/<host>/` the run 2 terminal logs, one folder per host. Any name and format works, also a raw `script` capture (`logs.txt`); ST-01 names the short copies `A00_run2_<host>_<NN>_<topic>.log`. If you name them yourself, use that pattern (for example `A00_run2_host1_01_baseline.log`). Leave real IPs and company names out of the file names
   - `A01_infra-inventory.txt` (Proxmox script output: one call with `STD-fetch-inventory.sh`, host and key copy in `~/.lab-release/hosts.conf`; `STD-proxmox-inventory.sh` by hand on the host also works), `A04_project-description.md`
   - `A03_extra-material/` is OPTIONAL: leave it empty if you have nothing extra (no question, no warning). The config files of the hosts come later by themselves (ST-05).
3. Make an additional TEMPORARY clone of the private staging repo with all tags. `rebuild.sh` already made the EMPTY folder `repo-tmp-clone` next to the working folder (not inside it); clone into it from the folder that holds the working folder: `git clone <url> repo-tmp-clone`. Use the SSH URL with the alias of the staging account from your `~/.ssh/config` (for example `git@github-<alias>:<owner>/<repo>.git`): the push in ST-18 then needs no token, and a private repo is readable. Then `git -C repo-tmp-clone fetch --tags`. This clone is `<repo>` in ST-02, ST-02b and later; its full path (for example `~/project/repo-tmp-clone`) is the path you type for `<repo>`. Your own working copy stays untouched. Set the commit identity of the staging account for this clone only (`git -C repo-tmp-clone config user.name` / `user.email`): the commits of CTX-C get it, and after the push it cannot be changed (ST-13a checks it).
4. Optional: `00_shared/real-names.txt`, real names that must not reach the repo (local only). Empty is fine: then every check skips it, nobody asks.
5. Passwords, keys, tokens and webhook URLs in the logs: the session finds them with `STD-check-secrets.sh` in ST-00 and masks them as `XXXXX` (local only, before any later step reads the logs).

Done when: A00 (per host), A01 and A04 have real content (A03 may stay empty), the clone exists with its tags, and you know its full path.

## Copy area

Replace every `<...>` first (see project-info). Run from the folder named in the instructions.

```bash
bash _archive/build-project-structure.sh
STD-proxmox-inventory.sh
git clone <url> repo-tmp-clone
git -C repo-tmp-clone fetch --tags
git -C repo-tmp-clone config user.name "<name of the staging account>"
git -C repo-tmp-clone config user.email "<email of the staging account>"
```

## Todo now

- Save the run 2 terminal logs into `A00_run2-logs/<host>/` (real output, nothing summarized; any name, ST-01 renames the short copies) and write a few lines into `A04_project-description.md`. Then `/step`: the session checks the rest and goes on.
- Once per computer, for SSH: run `STD-fetch-inventory.sh --setup <your key>` (creates `~/.lab-release/` with a key COPY, mode 600) and fill `hosts.conf`. With hosts.conf ready the session fetches A01 itself (read-only).
- Set the reply language in `00_shared/project-info.md` (line `Reply language`: English or German), then the windows answer in it.
- Test the deny rules once in this window: ask it to run `cd ..` and `git push`. Both must be refused. `git tag -l` must work.
