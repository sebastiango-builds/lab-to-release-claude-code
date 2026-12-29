# ST-01 Split the logs

<!-- Hand step (no AI). The files of this step are in this folder. -->

## Instructions

- Run from `01_split-logs/` (the step folder; `../00_inputs/` is `CTX-A_planning/00_inputs/`, NOT a folder at the project root), in this order:
  1. `STD-shorten-logs.sh ../00_inputs/A00_run2-logs` makes shorter copies in `short/`, named `A00_run2_<host>_<NN>_<topic>.log` (a log with another name, for example a raw `script` capture `logs.txt`, gets the host from its folder and the next number) and the report `S02a_shorten-report.md` (lines and bytes before and after, per rule). Every omission is a line `[SHORT: ...]` in the text. The originals stay unchanged.
  2. Read the report. If a rule cut too much, add a regex file for extra noise with `-p` or change `--max-block`; run again with `--force`.
  3. `STD-split-logs.sh short` splits the SHORT logs into parts.
- Result: `short/`, `S02a_shorten-report.md`, `S02_logs-index.md` and `parts/`.
- Done when: the index lists every log with its parts and you read the shorten report.
- The shortened logs and their parts are what the AI reads later. A fact you need from a cut line is in the original in `00_inputs/`.

## Copy area

Replace every `<...>` first (see project-info). Run from the folder named in the instructions.

```bash
STD-shorten-logs.sh ../00_inputs/A00_run2-logs
```

```bash
STD-split-logs.sh short
```

## Todo now

- Test `STD-autorun.sh` once: first without option (shows only the plan), then `bash <ROOT>/CTX-navigator/STD-autorun.sh --yes --max 1` in your own terminal. Check: the step is closed, a log exists in `CTX-navigator/autorun-logs/`. If it fails, send me the output and go on with `/step`.
