#!/usr/bin/env bash
# STD-shorten-logs.sh  (workflow ST-01, before STD-split-logs.sh)
# Makes terminal logs (MobaXterm, ssh sessions) shorter. The originals are only read, never changed.
# Every omission is visible in the text as a line  [SHORT: ... ]  and counted in the report.
# Any log name works (logs.txt, a raw `script` capture): the short copy is named A00_run2_<host>_<NN>_<topic>.log, host from the folder.
#
#   STD-shorten-logs.sh [-o OUT_DIR] [-r REPORT] [-p PATTERNS] [--max-block N] [--max-line N] [--force] <log-file-or-folder>...
#
#   -o OUT_DIR     where the short logs are written, same file names (default ./short)
#   -r REPORT      report file (default ./S02a_shorten-report.md)
#   -p PATTERNS    extra noise lines to drop, one regex per line (# = comment); added to the built-in list
#   --max-block N  an output block longer than N lines keeps the first 80 and the last 40 lines (default 200)
#   --max-line N   lines longer than N characters are cut (default 400)
#   --force        overwrite existing output
#   -h             this help
#
# Rules, in this order (the report counts each one):
#   R1 clean        ANSI colour codes, carriage returns, cursor moves, trailing spaces; raw captures of `script`: window titles,
#                   links and full-screen programs (vim, less: one marker line); a pasted command shown highlighted keeps its plain copy
#   R2 timestamps   the [YYYY-MM-DD hh:mm:ss] prefix of the logger is removed; every prompt line (a command) keeps its time
#                   as [hh:mm:ss]; lines that carry only a timestamp are dropped; a new date is written as  # date: ...
#   R3 banner       login banners (MobaXterm, Debian motd); the 'Linux ...' and 'Last login' lines stay
#   R4 echo         a command that the terminal printed twice (typed and echoed, also a pasted block of lines): the second copy goes
#   R5 progress     apt/dpkg progress frames (0% [Working]), 'Reading package lists... 50%' (the 'Done' line stays)
#   R5b frames      docker build / compose status blocks that are redrawn ([+] Building 0.4s, [+] up 3/4): only the last frame stays
#   R6 empty prompt prompt lines without a command (user pressed Enter)
#   R7 repeats      3 or more identical lines in a row (at least 8 characters) become one line with [x N]; the same for lines that differ only
#                   in a trailing time (docker compose progress: the last one stays)
#   R8 long block   very long output blocks keep head and tail; lines with error, warn, fail, denied, refused,
#                   not found, no such, cannot, timed out, RESULT are never dropped
#   R9 long line    lines over --max-line characters are cut
# Not done here: secrets and real names (STD-check-secrets.sh and the scrub step do that, see ST-02b/ST-12).
set -euo pipefail

OUT="./short"; REPORT="./S02a_shorten-report.md"; PATTERNS=""; MAXBLOCK=200; MAXLINE=400; FORCE=0
usage() { sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "ERROR: $*" >&2; exit 1; }

inputs=()
while [ $# -gt 0 ]; do
  case "$1" in
    -o) [ $# -ge 2 ] || die "-o needs a value"; OUT="$2"; shift 2 ;;
    -r) [ $# -ge 2 ] || die "-r needs a value"; REPORT="$2"; shift 2 ;;
    -p) [ $# -ge 2 ] || die "-p needs a value"; PATTERNS="$2"; shift 2 ;;
    --max-block) [ $# -ge 2 ] || die "--max-block needs a value"; MAXBLOCK="$2"; shift 2 ;;
    --max-line) [ $# -ge 2 ] || die "--max-line needs a value"; MAXLINE="$2"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) inputs+=("$1"); shift ;;
  esac
done
[ "${#inputs[@]}" -gt 0 ] || { usage >&2; exit 2; }
command -v python3 >/dev/null || die "python3 is needed"
[ -z "$PATTERNS" ] || [ -f "$PATTERNS" ] || die "patterns file not found: $PATTERNS"

files=()
for i in "${inputs[@]}"; do
  if [ -d "$i" ]; then
    while IFS= read -r f; do files+=("$f"); done < <(find "$i" -type f \( -name '*.log' -o -name '*.txt' \) | sort)
  elif [ -f "$i" ]; then files+=("$i")
  else die "not found: $i"; fi
done
[ "${#files[@]}" -gt 0 ] || die "no log files found (*.log, *.txt)"
mkdir -p "$OUT"
if [ "$FORCE" = 0 ]; then
  [ ! -e "$REPORT" ] || die "$REPORT exists (use --force)"
fi

python3 -I - "$OUT" "$REPORT" "$PATTERNS" "$MAXBLOCK" "$MAXLINE" "$FORCE" "${files[@]}" <<'PY'
import os, re, sys, datetime
out, report, pat_file, maxblock, maxline, force = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]), sys.argv[6] == '1'
files = sys.argv[7:]
# output names: A00_run2_<host>_<NN>_<topic>.log (what STD-split-logs.sh needs); any other name (logs.txt, session.log)
# gets the host from its folder (A00_run2-logs/<host>/) and the next free number of that host
NAMEOK = re.compile(r'^A00_run2_[^_]+_\d+_.+\.log$')
dsts = {}; used = {}
for path in files:
    b = os.path.basename(path)
    if NAMEOK.match(b):
        dsts[path] = b; h = b.split('_')[2]; used.setdefault(h, set()).add(int(b.split('_')[3]))
for path in files:
    if path in dsts: continue
    h = re.sub(r'[^A-Za-z0-9.-]', '-', os.path.basename(os.path.dirname(os.path.abspath(path)))) or 'host'
    topic = re.sub(r'[^A-Za-z0-9.-]+', '-', os.path.splitext(os.path.basename(path))[0]).strip('-').lower() or 'log'
    nn = 1
    while nn in used.setdefault(h, set()): nn += 1
    used[h].add(nn)
    dsts[path] = 'A00_run2_%s_%02d_%s.log' % (h, nn, topic)
    print('name: %s -> %s' % (path, dsts[path]))
if not force:
    for d in dsts.values():
        if os.path.exists(os.path.join(out, d)): sys.exit('ERROR: %s exists (use --force)' % os.path.join(out, d))

ANSI = re.compile(r'\x1b\[[0-?]*[ -/]*[@-~]|\x1b[()][A-Za-z0-9]|\x1b[=>78]')
# typescripts of 'script' (and other raw terminal captures): OSC titles and links, DCS strings, full-screen programs
OSC = re.compile(r'\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1bP[^\x1b]*\x1b\\')
ALTSCR = re.compile(r'\x1b\[\?(?:1049|1047|47)h.*?(?:\x1b\[\?(?:1049|1047|47)l|\Z)', re.S)
HILITE = re.compile(r'\x1b\[7m(.*?)\x1b\[27m(\x08*)')
CSI = re.compile(r'\x1b\[([0-?]*)[ -/]*([@-~])')

def screen_line(l):
    """Replay one line like a terminal: carriage return, backspace, cursor left/right, erase. Other codes are dropped."""
    buf = []; col = 0; i = 0; n = len(l); fresh = False   # text after a carriage return replaces the line (old rule, MobaXterm logs)
    while i < n:
        ch = l[i]
        if ch == '\x1b':
            m = CSI.match(l, i)
            if m:
                arg, op = m.group(1), m.group(2)
                num = int(arg) if arg.isdigit() else 1
                if op in 'CDG': fresh = False   # a cursor move after a carriage return is a redraw: keep what is there
                if op == 'C': col += num
                elif op == 'D': col = max(0, col - num)
                elif op == 'G': col = max(0, num - 1)
                elif op == 'K' and arg in ('', '0'): del buf[col:]
                elif op == 'P': del buf[col:col + num]
                elif op == '@': buf[col:col] = [' '] * num
                i = m.end(); continue
            m = ANSI.match(l, i)
            i = m.end() if m else i + 1
            continue
        if ch == '\r': col = 0; fresh = True
        elif ch == '\b': col = max(0, col - 1)
        elif ch == '\x07' or ord(ch) < 32 and ch != '\t': pass
        else:
            if fresh: buf = []; fresh = False
            while len(buf) < col: buf.append(' ')
            if col < len(buf): buf[col] = ch
            else: buf.append(ch)
            col += 1
        i += 1
    return ''.join(buf)

def typescript_clean(raw, cnt):
    """Full-screen programs become one marker line; a pasted command shown highlighted and then again plain keeps only the plain copy."""
    def alt(m):
        cnt['R1 clean'] += m.group(0).count('\n') + 1
        return '\n[SHORT: full-screen program (editor or pager), %d screen lines omitted; text typed there is not in the log]\n' % (m.group(0).count('\n') + 1)
    raw = ALTSCR.sub(alt, raw)
    raw = OSC.sub('', raw)
    ls = raw.split('\n')
    plain = [ANSI.sub('', HILITE.sub('', x)).replace('\r', '') for x in ls]
    out = []
    for k, x in enumerate(ls):
        if HILITE.search(x):
            def drop(m):
                t = ANSI.sub('', m.group(1)).strip()
                if m.group(2): return m.group(1) + m.group(2)   # backspaces follow: the plain copy overwrites it in place
                later = ' '.join(plain[k:k + 40])
                return '' if t and t in later else m.group(1)
            y = HILITE.sub(drop, x)
            if not screen_line(y).strip() and screen_line(x).strip():
                cnt['R4 echo'] += 1; continue
            x = y
        out.append(x)
    return '\n'.join(out)
TS = re.compile(r'^\[(\d{4}-\d\d-\d\d) (\d\d:\d\d:\d\d)\] {0,2}(.*)$')
PROMPT = re.compile(r'^(?:\([^)]*\) ?)?[\w.-]+@[\w.-]+:[^\n#$]*[#$] ?(.*)$')
PROG = re.compile(r'^\s*\d+% \[|^\s*\d+%\s*$|^Progress: \[\s*\d+%\]')
PROG2 = re.compile(r'^(Reading package lists|Building dependency tree|Reading state information)\.\.\. \d+%\s*$')
BANNER = [re.compile(x) for x in [
    r'^\s*=~=~=~', r'MobaXterm', r'\(SSH client, X server', r'^\s*SSH session to ', r'^\s*(Direct SSH|SSH compression|SSH-browser|X11-forwarding)\s*:',
    r'^\s*For more info, ctrl\+click', r'^The programs included with the Debian', r'^the exact distribution terms',
    r'^individual files in /usr/share/doc', r'^Debian GNU/Linux comes with ABSOLUTELY NO WARRANTY', r'^permitted by applicable law',
    r'^Authenticating with public key']]
KEEPALWAYS = re.compile(r'error|warn|fail|denied|refused|not found|no such|cannot|can\'t|timed out|timeout|unreachable|no route|RESULT|VERDICT', re.I)
if pat_file:
    for l in open(pat_file, encoding='utf-8', errors='replace'):
        l = l.rstrip('\n')
        if l.strip() and not l.lstrip().startswith('#'):
            BANNER.append(re.compile(l))
KEEP_BANNER = re.compile(r'^Linux \S+ |^Last login')

rules = ['R1 clean', 'R2 timestamps', 'R3 banner', 'R4 echo', 'R5 progress', 'R5b frames', 'R6 empty prompt', 'R7 repeats', 'R8 long block', 'R9 long line']
os.makedirs(out, exist_ok=True)
rows = []

def mark(txt): return '[SHORT: %s]' % txt

for path in files:
    raw = open(path, encoding='utf-8', errors='replace', newline='').read().replace('\r\n', '\n')
    cnt = {r: 0 for r in rules}
    n_in = raw.count('\n') + (0 if raw.endswith('\n') else 1)
    b_in = len(raw.encode())
    if '\x1b' in raw: raw = typescript_clean(raw, cnt)
    src = raw.split('\n')
    if src and src[-1] == '': src.pop()
    # R1
    lines = []
    for l in src:
        o = l
        l = screen_line(l).rstrip()
        l = re.sub(r'(\S) {20,}(\d+(\.\d+)?m?s)$', r'\1  \2', l)
        if l != o.rstrip('\n'): cnt['R1 clean'] += 1
        lines.append(l)
    # R2: split into (ts, text); drop ts-only lines
    items = []  # (date, time, text)
    last_date = None; last_time = None
    pend_blank = 0
    for l in lines:
        m = TS.match(l)
        if m:
            d, t, rest = m.group(1), m.group(2), m.group(3).rstrip()
            last_date, last_time = d, t
            if rest == '':
                pend_blank += 1
                cnt['R2 timestamps'] += 1
                continue
            if pend_blank >= 2: items.append((last_date, last_time, ''))
            pend_blank = 0
            items.append((d, t, rest))
        else:
            if pend_blank >= 2: items.append((last_date, last_time, ''))
            pend_blank = 0
            items.append((last_date, last_time, l))
    # R3 banner
    kept = []
    for d, t, x in items:
        if x and any(b.search(x) for b in BANNER) and not KEEP_BANNER.search(x) and not KEEPALWAYS.search(x):
            cnt['R3 banner'] += 1; continue
        kept.append((d, t, x))
    items = kept
    # R4 echo (typed + echoed command, also pasted blocks)
    res = []; i = 0
    while i < len(items):
        d, t, x = items[i]
        res.append((d, t, x))
        m = PROMPT.match(x)
        if m and m.group(1).strip():
            cmd = m.group(1).strip()
            found = False
            for k in range(0, 81):
                j = i + 1 + k
                if j >= len(items): break
                if items[j][2].strip() == cmd and all(items[i + 1 + q][2] == items[j + 1 + q][2] for q in range(k)) and j + k < len(items):
                    # lines i+1..i+k are the paste, j..j+k its echo
                    res.extend(items[i + 1:i + 1 + k])
                    omitted = k + 1
                    cnt['R4 echo'] += omitted
                    res.append((d, t, mark('echo of the command above, %d line%s omitted' % (omitted, '' if omitted == 1 else 's')) if k else '__ECHO1__'))
                    i = j + k
                    found = True
                    break
            if not found:
                # variant: the last pasted line and the echoed command run together on one line  (<last paste line><command>)
                for k in range(1, 81):
                    j = i + k
                    if j + k >= len(items): break
                    xj = items[j][2]
                    if len(xj) > len(cmd) and xj.endswith(cmd) and all(items[i + 1 + q][2] == items[j + 1 + q][2] for q in range(k - 1)) \
                       and items[j + k][2] == xj[:-len(cmd)]:
                        res.extend(items[i + 1:j])
                        res.append((d, t, xj[:-len(cmd)]))
                        cnt['R4 echo'] += k + 1
                        res.append((d, t, mark('echo of the command above, %d lines omitted' % (k + 1))))
                        i = j + k
                        break
            # if no echo found continue normally
        i += 1
    items = [(d, t, x) for d, t, x in res if x != '__ECHO1__']
    # R5 progress (one marker per command)
    res = []; run = 0
    for d, t, x in items:
        if PROG.match(x) or PROG2.match(x):
            run += 1; cnt['R5 progress'] += 1; continue
        if PROMPT.match(x) and run:
            res.append((None, None, mark('%d progress lines omitted' % run))); run = 0
        res.append((d, t, x))
    if run: res.append((None, None, mark('%d progress lines omitted' % run)))
    items = res
    # R5b redrawn frames: docker build / compose (BuildKit) redraws its whole status block many times ("[+] Building 0.4s (2/3)",
    # "[+] up 3/4", "[+] Running 2/3"); only the LAST frame of each run of the same kind is kept
    FRAME = re.compile(r'^\[\+\] (\w+)')
    res = []; blk = []
    RESLINE = re.compile(r'^\s*\S?\s*(Container|Network|Volume|Image)\s+(\S+)')
    def flush_frames():
        global blk
        hdr = [(k, FRAME.match(b[2]).group(1)) for k, b in enumerate(blk) if FRAME.match(b[2])]
        out = []; pos = 0; q = 0; dropped = 0
        while q < len(hdr):
            r = q
            while r + 1 < len(hdr) and hdr[r + 1][1] == hdr[q][1]: r += 1
            if r > q:
                s0 = hdr[q][0]; out.extend(blk[pos:s0])
                if hdr[q][1].lower() == 'building':
                    # BuildKit prints the whole block in every frame: the last frame is complete
                    e = hdr[r][0]; new = []
                else:
                    # compose (up, down, Running ...) redraws only changed lines: keep the last state of every resource
                    e = hdr[r + 1][0] if r + 1 < len(hdr) else len(blk)
                    last = {}; order = []; rest = []
                    for b in blk[s0:e]:
                        m = RESLINE.match(b[2])
                        if m:
                            key = (m.group(1), m.group(2))
                            if key not in last: order.append(key)
                            last[key] = b
                        elif not FRAME.match(b[2]) and b[2].strip() and b in blk[hdr[r][0]:e]:
                            rest.append(b)
                    new = [blk[hdr[r][0]]] + [last[k] for k in order] + rest
                n = (e - s0) - len(new)
                if n > 0: out.append((None, None, mark('%d lines of redrawn progress frames omitted (last state kept)' % n)))
                out.extend(new); dropped += max(n, 0); pos = e
            q = r + 1
        out.extend(blk[pos:])
        res.extend(out); cnt['R5b frames'] += dropped
        blk = []
    for it in items:
        if PROMPT.match(it[2]):
            flush_frames(); res.append(it)
        else:
            blk.append(it)
    flush_frames()
    items = res
    # R6 empty prompts
    res = []
    for d, t, x in items:
        m = PROMPT.match(x)
        if m and not m.group(1).strip():
            cnt['R6 empty prompt'] += 1; continue
        res.append((d, t, x))
    items = res
    # collapse blank runs left over
    res = []
    for d, t, x in items:
        if x == '' and res and res[-1][2] == '': continue
        res.append((d, t, x))
    items = res
    # R7 repeats: identical lines, or lines that differ only in a trailing time (docker compose progress: 0.1s, 0.2s ...)
    TAILTIME = re.compile(r'\s+\d+(\.\d+)?m?s\s*$')
    res = []; i = 0
    while i < len(items):
        x = items[i][2]
        key = TAILTIME.sub('', x)
        j = i
        while j + 1 < len(items) and TAILTIME.sub('', items[j + 1][2]) == key and len(key.strip()) >= 8 and not PROMPT.match(x): j += 1
        n = j - i + 1
        if n >= 3 and len(key.strip()) >= 8 and not x.startswith('[SHORT') and not PROMPT.match(x):
            same = all(items[q][2] == x for q in range(i, j + 1))
            last = items[j]
            res.append((last[0], last[1], '%s  %s' % (re.sub(r'\s{3,}', '  ', last[2]), mark('x %d%s' % (n, '' if same else ', only the time differs; last one shown')))))
            cnt['R7 repeats'] += n - 1
        else:
            res.extend(items[i:j + 1])
        i = j + 1
    items = res
    # R8 long blocks (output between prompt lines)
    res = []; block = []
    def flush_block():
        global block
        if len(block) > maxblock:
            head, mid, tail = block[:80], block[80:-40], block[-40:]
            keep = [b for b in mid if KEEPALWAYS.search(b[2])]
            om = len(mid) - len(keep)
            res.extend(head)
            if om > 0: res.append((None, None, mark('%d lines of a long output omitted (head 80 and tail 40 kept; error lines kept)' % om)))
            res.extend(keep); res.extend(tail)
            cnt['R8 long block'] += om
        else:
            res.extend(block)
        block = []
    for it in items:
        if PROMPT.match(it[2]):
            flush_block(); res.append(it)
        else:
            block.append(it)
    flush_block()
    items = res
    # R9 long lines + output with time on prompt lines
    out_lines = []; cur_date = None
    for d, t, x in items:
        if d and d != cur_date:
            out_lines.append('# date: %s' % d); cur_date = d
        if len(x) > maxline:
            x = x[:maxline] + ' ' + mark('line cut, %d characters' % len(x)); cnt['R9 long line'] += 1
        m = PROMPT.match(x)
        if m and t:
            x = '[%s] %s' % (t, x)
        out_lines.append(x)
    text = '\n'.join(out_lines) + '\n'
    dst = os.path.join(out, dsts[path])
    open(dst, 'w', encoding='utf-8').write(text)
    rows.append((dsts[path], n_in, len(out_lines), b_in, len(text.encode()), cnt))

with open(report, 'w', encoding='utf-8') as f:
    f.write('# S02a shorten report\n\nmade: %s by STD-shorten-logs.sh. The originals are unchanged. Every omission is marked in the short log as [SHORT: ...].\n\n' % datetime.datetime.now().strftime('%Y-%m-%d %H:%M'))
    f.write('| file | lines original | lines short | bytes original | bytes short | ' + ' | '.join(rules) + ' |\n')
    f.write('|' + '---|' * (5 + len(rules)) + '\n')
    for name, a, b, ba, bb, c in rows:
        f.write('| %s | %d | %d | %d | %d | ' % (name, a, b, ba, bb) + ' | '.join(str(c[r]) for r in rules) + ' |\n')
    f.write('\nThe rule columns count lines (R1: lines changed, R9: lines cut). R2 timestamps: lines that carried only a time. Timestamps of commands are kept as [hh:mm:ss].\n')
for name, a, b, ba, bb, c in rows:
    print('%-45s %6d -> %6d lines   %8d -> %8d bytes' % (name[:45], a, b, ba, bb))
print('report: %s   short logs: %s' % (report, out))
PY
