# Lab to Release with Claude Code

Turns homelab work into verified, documented Git releases with Claude Code: read-only host discovery, guardrails, tests over SSH, release automation.

Independent project, not affiliated with Anthropic.

## What it is

After a day in the lab there are terminal logs, a changed VM and a rough idea of what was built. This kit turns that into a clean release of the project repo: a README and docs that match the hosts, evidence for every claim, small commits, a pull request, an annotated tag and a check of the result.

The kit is a set of Bash scripts, step files and prompts. It steers three Claude Code sessions with a step list in a CSV. The AI reads, writes and checks; fixed scripts do everything that touches a host or Git; the user keeps the decisions and the steps that cannot be undone.

- **In scope:** Linux lab VMs on Proxmox VE, reached over SSH (also through a jump host), one Git repo per project, GitHub.
- **Out of scope:** changing hosts, deploying, Windows hosts, CI.

## Chapters

Each tag of this repo adds one chapter: its description in `docs/chapters/` and its files in `kit/`.

| release | chapter | DevOps capability |
|---|---|---|
| v0.1.0 | [Lab discovery and baseline](docs/chapters/v0.1.0-lab-discovery-and-baseline.md) | read-only Proxmox inventory and host baseline over SSH through a jump host, log processing, snapshots |
| v0.2.0 | AI-assisted workflow (next) | step state machine in a CSV, three Claude Code sessions, headless autorun, human in the loop |
| v0.3.0 | Security guardrails (planned) | deny rules, static check of shell code, secret and file scans, guarded release folder |
| v0.4.0 | Testing and verification (planned) | evidence audit, read-only tests on the host, GO/NO-GO gate, preflight |
| v0.5.0 | Release engineering (planned) | commit cards, staging first, PR and merge, annotated tag, post-release verification, kit build and smoke test |

This release holds chapter 1. The kit is complete at v0.5.0; until then `kit/` holds only the files of the chapters released so far.

## This release: lab discovery and baseline

```mermaid
flowchart LR
    pc[this computer<br/>fixed kit scripts] -- "SSH, optional jump host,<br/>script copied by scp" --> pve[Proxmox VE host<br/>inventory, read-only]
    pc -- "SSH, optional jump host,<br/>script on stdin" --> vm[lab VMs<br/>baseline, read-only]
    pve -- "inventory" --> in[(inputs of the<br/>later steps)]
    vm -- "facts, config files" --> in
    logs[terminal logs] -- "shortened, split" --> in
```

- **Read-only discovery.** A fixed script reads the Proxmox inventory: it is copied into a work folder on the hypervisor, runs there and only reads. A second fixed script takes the baseline of every lab VM; it is sent on stdin, so nothing is copied to or left on the VM.
- **Logs into input.** Raw terminal logs of the lab work are shortened and split per host, so the later steps read facts instead of noise. Every cut is marked in the text.
- **Snapshots.** Repo info and file listings with a sha256 per file, for the later comparison.

Details, the script table and the design decisions: [docs/chapters/v0.1.0-lab-discovery-and-baseline.md](docs/chapters/v0.1.0-lab-discovery-and-baseline.md).

## Prerequisites and usage

Linux or WSL with bash, git, GNU `grep` (with `-P`), `awk`, `sed`, `sha256sum`, `ssh` and `scp`; optional `python3` and ShellCheck. Host names, users, keys and VM ids are never in the kit: they live in one config file outside the project, and the keys there are copies with mode 600.

```bash
STD-fetch-inventory.sh --setup <original-key-file>   # once: config template and a key copy
STD-fetch-inventory.sh                               # shows the plan, runs nothing
STD-fetch-inventory.sh --yes                         # reads the Proxmox inventory
STD-run-rebaseline.sh run --user <user> --key <key-copy> --host <name>=<ip>   # baseline per VM
STD-shorten-logs.sh <log-file-or-folder>             # readable logs, originals untouched
```

The scripts are the source files of the kit, not an installer: in a real run the kit copies them into its step folders and the sessions call them there.

## Maturity and limitations

- Lab tool, tested in four release runs of one homelab project (one VM on Proxmox VE behind a jump host) between 2026-12-13 and 2026-12-25.
- Not tested: more than one VM per run, hosts without Docker, Windows hosts.
- The file names keep the kit's IDs (`STD-*.sh`, `ST-*.md`), because the step list and the prompts refer to them by these names.

## Lessons learned

- A fixed, reviewed baseline script beats commands written by the AI for each host: fewer steps, the same commands on every run, no check per command.
- `sudo -n` instead of a password prompt: the baseline never waits for input; without passwordless sudo it runs as the login user and says so.
- Facts from the host win over earlier answers; nobody is asked what the host can tell.

## Repository layout

```
docs/chapters/   one page per release
kit/
├── toolbox/     STD-*.sh scripts
├── steps/       ST-*.md, one file per script or user step
└── seed/        templates
```

The files in `kit/` are kit revision r105 (2026-12-25), with example host names and addresses replaced by placeholders.

## License

MIT, see [LICENSE](LICENSE).
