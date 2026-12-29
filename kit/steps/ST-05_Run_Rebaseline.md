# ST-05 Run the rebaseline on the hosts

<!-- The session runs this step itself: a fixed, read-only kit script, settings from ~/.lab-release/hosts.conf. -->

## Instructions

- The rebaseline is a fixed, read-only script of the kit: `STD-rebaseline-facts.sh` (identity, OS, network, ports, firewall, services, containers, versions, and the config files of every Compose project; never `.env*`, keys or logs). Nothing to write or check before.
- Fastest: keep user, key and (optional) jump host in `~/.lab-release/hosts.conf` (outside the project, the key as a COPY in `~/.lab-release/keys/`, see `STD-fetch-inventory.sh --setup`; keys: `BASE_USER`, `BASE_KEY`, optional `BASE_HOSTS="name=ip name=ip"`, `BASE_VIA`, `BASE_VIA_KEY`). Without `BASE_HOSTS` name and first IPv4 of every guest are taken from A01. Then one command in this folder: `STD-run-rebaseline.sh run`. It runs the script on every host over SSH (nothing is copied to or left on the hosts) and writes `A12_baseline-<host>.txt`. The config files of the Compose projects (often typed in an editor, so not in any log) go to `../00_inputs/A03_extra-material/<host>/<path on the host>`; A12 lists them.
- Jump host (for example the firewall): `BASE_VIA`, `BASE_VIA_KEY` in hosts.conf, or `--via <user>@<jump> --via-key <keyfile>`. Both keys stay on this computer.
- By hand instead: copy `STD-rebaseline-facts.sh` to the host, run `bash STD-rebaseline-facts.sh` there and save the whole output as `06_run-rebaseline/A12_baseline-<host>.txt`.
- Commands that need root use `sudo -n`; without passwordless sudo they print a note and the run goes on.
- Secret check of A12 and the fetched files: `STD-check-secrets.sh . --policy keep --terms ../../00_shared/real-names.txt` and the same for `../00_inputs/A03_extra-material`.
- Done when: there is one A12 file per host, none is empty, each ends with `### END facts`.

## Copy area

Run from this folder (`06_run-rebaseline/`).

```bash
STD-run-rebaseline.sh run
STD-run-rebaseline.sh run --user <user> --key <keyfile> --host <name>=<ip>
STD-check-secrets.sh . --policy keep --terms ../../00_shared/real-names.txt
STD-check-secrets.sh ../00_inputs/A03_extra-material --policy keep --terms ../../00_shared/real-names.txt
```

## Todo now

- Nothing, the session runs it. If a host is missing or its address is wrong (a guest with several addresses gets the first one), put `BASE_HOSTS="name=ip ..."` into `~/.lab-release/hosts.conf` and say `/step` again.
