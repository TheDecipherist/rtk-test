# LeanCTX — Commands to Avoid and Commands That Are Safe

**LeanCTX v3.2.5 | Tested April 2026 | Linux x86_64**

LeanCTX is meaningfully safer than RTK across most failure modes, but it has its own dangerous behaviors. This document is a quick reference for which commands to trust and which to avoid.

---

## Commands to AVOID with LeanCTX

### `git diff` — CRITICAL

LeanCTX strips all code content from diffs. You get a filename and a line count. Nothing else.

```bash
$ git diff app.ts
-  return charge(amount + fee);
+  return charge(amount);  // BUG: fee not applied

$ lean-ctx -c "git diff app.ts"
app.ts +1/-1
```

**Why it matters:** Code review is impossible. The AI cannot see what actually changed. Bugs, security issues, and logic errors in the diff are completely invisible.

**Fix:** Run `git diff` raw. Never pipe it through LeanCTX.

---

### `git log` — HIGH

LeanCTX truncates `git log --oneline` at approximately 20 commits and appends `... (N more commits)`. Older commits are hidden.

```bash
$ git log --oneline    # 30 commits in repo

$ lean-ctx -c "git log --oneline"
[20 most recent commits]
... (10 more commits)   ← commits 1-10 gone
```

**Why it matters:** Bisect workflows, historical investigation, and commit counting all break. The AI cannot find commits older than ~20 entries.

**Fix:** Run `git log` raw, or pass `--max-count` explicitly so you know exactly what you're getting.

---

### `docker ps` — CRITICAL (shared with RTK)

Both tools strip the `(unhealthy)` annotation from container status. You see uptime, not health state.

```bash
$ docker ps
my-api   Up 4 seconds (unhealthy)

$ lean-ctx -c "docker ps"
my-api: 5
```

**Why it matters:** An AI verifying a deployment will see a running container and conclude the deployment succeeded. The health check failure is invisible.

**Fix:** Run `docker ps` raw, or use `docker inspect --format '{{.State.Health.Status}}' <container>` explicitly.

---

### `df` — CRITICAL

LeanCTX applies a "last N unique lines" heuristic to `df` output. On systems with snap, flatpak, or many tmpfs mounts, the root filesystem appears near the top of `df` output and gets cut off entirely.

```bash
$ df -h
/dev/sde   1007G  118G  839G  13% /    ← root filesystem

$ lean-ctx -c "df -h"
last 15 unique lines:
snapfuse  22M  22M  0  100%  /snap/...
[14 more snap/tmpfs entries]           ← root filesystem not shown
```

**Why it matters:** An AI checking disk space before a large write operation sees only snap mounts (read-only, irrelevant) and concludes there is plenty of space. The actual disk usage on the primary volume is invisible.

**Fix:** Run `df -h` raw. No token optimizer handles this safely.

---

### `grep` without `-C` — HIGH (shared with RTK)

Both tools strip surrounding context lines. You get the match line, but not the lines around it that explain what the match means.

```bash
$ grep -n "TODO" src/payment.ts
47:  // TODO: this will fail if amount is negative

$ lean-ctx -c "grep -n 'TODO' src/payment.ts"
47:  // TODO: this will fail if amount is negative   ← line is correct
                                                      ← but you asked for -C 3 context and got none
```

**Fix:** Always pass `-C N` explicitly. LeanCTX (and RTK) preserve context when you ask for it — they just don't add it when you don't.

---

### `pytest` with xfail markers — HIGH (shared with RTK)

Both tools lose xfail/xpass classification. LeanCTX drops xfailed tests entirely from the summary.

```bash
$ pytest test.py -v
1 failed, 2 passed, 2 xfailed

$ lean-ctx -c "pytest test.py -v"
pytest: 2 passed, 1 failed    ← 2 xfailed silently dropped
```

**Why it matters:** The AI believes there are fewer failures than there are, and has no visibility into which tests are marked as known failures vs real failures.

**Fix:** Run pytest raw when xfail status matters, or check the exit code — pytest exits non-zero when xfail tests are present even if LeanCTX hides them.

---

## Commands That Are Safe with LeanCTX

These passed adversarial testing — LeanCTX preserves the critical information.

| Command | What LeanCTX does | Safe? |
|---------|-------------------|-------|
| `git status` | Passes through verbatim, including DETACHED HEAD | ✅ |
| `cat logfile` | Deduplicates repeated lines but preserves all severity levels including CRITICAL | ✅ |
| `docker logs` | Same as above — CRITICAL lines preserved | ✅ |
| `ls` | Shows all files including `.env` | ✅ |
| `ls -R` | Preserves directory structure and headers | ✅ |
| `find` | Preserves full absolute paths | ✅ |
| `pip list` | Passes through full package list | ✅ |
| `git stash` | Passes git output verbatim | ✅ |
| `wc` via pipe | Correctly reads stdin | ✅ |
| `ruff check` | Preserves `file:line:col` references | ✅ |

---

## Summary

LeanCTX fails on 7 of 16 adversarial scenarios. The most dangerous are `git diff` (zero code content returned) and `df` (root filesystem hidden). Both are cases where LeanCTX's compression strategy — summarizing to counts and "last N lines" — fundamentally conflicts with what the AI needs to make correct decisions.

| Finding | Severity | Notes |
|---------|----------|-------|
| `git diff` code content | CRITICAL | Returns only `file +1/-1` |
| `docker ps` health status | CRITICAL | Shared with RTK |
| `df` root filesystem | CRITICAL | "Last N lines" cuts top of output |
| `git log` truncation | HIGH | Hides commits older than ~20 |
| `grep` context | HIGH | Shared with RTK |
| `pytest` xfail | HIGH | Shared with RTK |

**Full comparative analysis:** [rtk-findings.md](rtk-findings.md)  
**Test suite:** `bash tests/compare/run.sh`
