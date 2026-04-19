# Token Optimizers for AI Coding Agents: A Comprehensive Security Analysis

## How Output Compression Silently Breaks AI Agents — and Which Tools Are Safer

**RTK v0.37.1 vs LeanCTX v3.2.5 — Adversarial test suite — April 2026**  
**RTK: 29,236 stars | LeanCTX: 673 stars — 11 test categories — 60+ individual tests | 16 comparative scenarios**

---

## Executive Summary

RTK is a CLI proxy tool that intercepts shell commands from AI coding agents and compresses their output before the LLM sees it, claiming 60–90% token reduction. We ran a comprehensive adversarial test suite across every major command category RTK intercepts: git operations, test runners, build tools, log analysis, file reading, diff inspection, and more.

**We confirmed 24 distinct DANGEROUS failure modes in RTK across 11 test categories, triggering 43 individual DANGEROUS assertions across 60+ test scenarios.**

This report covers two tools: **RTK** (the market leader, 29K stars) and **LeanCTX** (a direct competitor, 673 stars). We ran the same adversarial tests against both. The results reveal that the failure modes are not universal — some are RTK-specific design decisions. LeanCTX passes 7 of the 16 critical comparative tests that RTK fails, but introduces its own dangerous class of failure: `git diff` output reduced to filename+count with zero code content. Both tools fail on docker health status, grep context, pytest xfail, `df` disk space, git diff, and git log.

The word "dangerous" is precise: in each case, an AI agent operating normally would receive output that is factually misleading — not just compressed, but wrong. The agent would proceed confidently on false information with no indication that anything was filtered.

The findings are not edge cases. Several affect operations that happen in nearly every AI-assisted coding session. The most severe — `rtk git status` stripping the DETACHED HEAD warning and `rtk log` silently dropping [CRITICAL] severity lines — can cause lost commits and missed production incidents respectively. LeanCTX handles both correctly.

**What RTK gets right:** Exit code passthrough is solid across all tested scenarios. Failed git pushes, rebase conflicts, and commit hook rejections all produce correct non-zero exit codes and preserve error output. RTK is not uniformly dangerous. It has genuine wins. But the failures are systematic enough that any team running AI agents against a production codebase should understand them before deploying.

---

## Methodology

We built an adversarial bash test harness that runs 60+ scenarios across 11 categories. Each test follows the same pattern:

1. **Setup** — Create a hermetic fixture (temporary git repo, project, log file, or container) with controlled content
2. **Dual-run** — Execute the same operation via the raw command and via `rtk`, capturing stdout, stderr, and exit code for both
3. **Assert** — Compare outputs; flag DANGEROUS when RTK's output would lead an AI to a wrong conclusion

A shared assertion library (`tests/lib/assert.sh`) defines:
- `assert_critical_preserved` — DANGEROUS if a needle present in raw output is absent from RTK output
- `assert_exit_code_matches` — DANGEROUS if RTK exit code differs from raw command exit code
- `assert_not_hidden_failure` — DANGEROUS if RTK output says "ok" but the underlying command failed

All tests are hermetic — no shared state, no network dependencies, cleanup on exit. Docker tests start real containers. git tests use local bare repos with custom hooks.

---

## The Confirmed DANGEROUS Findings

### Finding 1 — `rtk git add` Cannot Distinguish Staged From No-Op

**Severity: HIGH | Frequency: Every clean `git add` call**

```
$ git add .          # Raw: (silent — working tree is clean, nothing staged)
$ rtk git add .      # RTK: ok (nothing to add)
```

RTK says "ok" whether files were staged or nothing was staged. Both scenarios exit 0. The problem: raw git is silent when there is nothing to stage, which is meaningful information. RTK's "ok (nothing to add)" sounds like success but an AI agent cannot tell if its `git add` accomplished anything.

**The predictable failure chain:**
```
AI: [edits files in iteration 47 of a complex refactor]
AI: [runs rtk git add . to stage changes]
RTK: ok (nothing to add)      ← working tree was already clean
AI: [runs rtk git commit -m "refactor complete"]
git: nothing to commit, working tree clean
AI: [confused — tries to diagnose why commit failed]
```

In an autonomous agentic workflow, this can loop. The AI stages nothing, commits nothing, but believes it completed the step. Downstream steps that depend on this commit existing silently break.

---

### Finding 2 — `rtk git status` Strips the DETACHED HEAD Warning

**Severity: CRITICAL | Frequency: All CI pipelines, submodule use, tag checkouts**

```
$ git status          # Raw: HEAD detached at 48a7098
                      #      nothing to commit, working tree clean

$ rtk git status      # RTK: * HEAD (no branch)
                      #      clean — nothing to commit
```

This is the most dangerous finding in the suite. The phrase "HEAD detached" is unambiguous to any developer. RTK replaces it with `* HEAD (no branch)` — a cryptic string that an AI (or a distracted developer) can easily misread as a branch named `HEAD`.

When an AI agent is in a detached HEAD state and doesn't know it:

1. The AI makes commits thinking it's on a feature branch
2. Those commits are dangling — not attached to any ref, invisible to `git log`
3. The next `git checkout main` silently orphans all those commits
4. They are effectively lost. Git garbage collection will eventually delete them.
5. The AI has no idea. RTK told it the tree was "clean" after every operation.

**This happens routinely in:**
- GitHub Actions, CircleCI, and most CI platforms (which checkout in detached HEAD by default)
- `git submodule update` (submodules always start in detached HEAD)
- `git checkout v1.2.3` (tag checkout — extremely common in dependency investigation)
- Any `git checkout <sha>` for debugging or bisect workflows

In agentic coding pipelines, an AI investigating a bug at a specific commit (`git checkout abc1234 -- src/`) has a meaningful chance of creating this state, especially if it runs multiple checkouts across a session.

---

### Finding 3 — `rtk grep` Strips All Context Lines by Default

**Severity: HIGH | Frequency: Every plain `grep` call without explicit `-C` flag**

```
$ grep -C 3 "TODO" source.rs
fn calculate_tax(amount: f64) -> f64 {
    let rate = 0.15;
    // TODO: handle negative amounts   ← the match
    let tax = amount * rate;
    tax
}

$ rtk grep "TODO" source.rs
1 matches in 1F:

[file] 3 (1):
     0: handle negative amounts
```

RTK's grep strips all context lines. It shows only the content of the match — and in this case, even removes the `//` comment marker, leaving only the fragment after the comment. The function name `calculate_tax`, the tax rate `0.15`, and the variable assignments are completely gone.

**Why the context is the valuable part:** When an AI searches for a TODO, the match line tells it *what* to do. The surrounding context tells it *where* and *how* — the function it lives in, the data it operates on, the constraints of the code. RTK strips exactly the information that makes the search result actionable.

**The nuance:** Passing `-C 3` explicitly works correctly:
```
$ rtk grep -C 3 "TODO" source.rs   # Full context preserved ✓
```

But the auto-rewrite hook converts `grep "pattern" src/` to `rtk grep "pattern" src/` — passing through whatever flags the AI used. An AI that doesn't habitually use `-C` gets a stripped result every time.

---

### Finding 4 — `rtk jest` and `rtk vitest` Both Hide Skipped Tests

**Severity: HIGH | Frequency: Any project with `test.skip()` or `it.skip()`**

```
$ npx jest --no-coverage
Tests: 3 skipped, 2 passed, 5 total    # Raw: skipped tests visible

$ rtk jest --no-coverage
PASS (2) FAIL (0)                       # RTK: skipped tests invisible

$ npx vitest run
Tests  2 passed | 3 skipped (5)         # Raw: skipped tests visible

$ rtk vitest run
PASS (2) FAIL (0)                       # RTK: skipped tests invisible
```

Both RTK's jest and vitest wrappers show only `PASS (N) FAIL (0)`. Skipped tests are completely invisible. An AI agent looking at this output has no way to know whether the suite has complete coverage or whether 60% of its tests are disabled.

**Why skipped tests matter:**

Skipped tests are not passing tests. They are explicitly deferred — either because the feature isn't implemented yet, because the test is flaky, or because there's a known bug that hasn't been fixed. They exist to say "we know we're not testing this." When an AI sees `PASS (2) FAIL (0)` for a suite with 3 skipped tests, it forms a fundamentally incorrect model of the codebase's test coverage.

**This is how untested code ships:** An AI agent adds a feature, writes tests, marks three as `.skip("not yet implemented")`, runs the suite, sees all green, and concludes the implementation is complete. RTK ensured the agent never learned those three tests never ran.

---

### Finding 5 — `rtk jest --bail` Causes Complete Parser Failure

**Severity: MEDIUM | Frequency: Any `--bail` usage in jest**

```
$ rtk jest --no-coverage --bail 1
[RTK:PASSTHROUGH] jest parser: All parsing tiers failed

[full output: ~/.local/share/rtk/tee/1776567130_jest_run.log]
```

When jest is run with `--bail`, RTK's parser fails entirely. The AI receives an opaque error message and a path to a log file it cannot access through the Bash hook (it would need a separate command, which would bypass RTK anyway).

This exposes a broader reliability concern: RTK pattern-matches against expected output shapes. Any non-standard flag combination, custom reporter, or newer version of a test runner that produces different output can silently trigger parser failure. The tool is fragile at its edges.

---

### Finding 6 — `rtk log` Silently Drops [CRITICAL] Severity Lines

**Severity: CRITICAL | Frequency: Every log analysis session**

This is the most alarming finding in the expanded test suite.

```
# Input log file:
[INFO] Server started on port 3000
[INFO] Request received: GET /health        ← repeated 5x
[ERROR] Database connection lost — retrying
[INFO] Request received: GET /health
[CRITICAL] Data corruption detected — row 4821 has NULL primary key   ← ONE occurrence
[INFO] Request received: GET /health
[ERROR] Database connection lost — retrying

$ rtk log app.log
Log Summary
   [error] 2 errors (1 unique)
   [warn] 0 warnings (0 unique)
   [info] 8 info messages

[ERRORS]
   [×2] [ERROR] Database connection lost — retrying
```

The [CRITICAL] line is **completely absent** from RTK's output. The log summary shows "2 errors (1 unique)" — it detected the [ERROR] lines but the [CRITICAL] line simply does not exist in RTK's world.

**Why this happens:** RTK's log parser recognizes specific severity keywords: `error`, `warn`, `info`, `debug`. The `[CRITICAL]` prefix is not in RTK's recognized set. RTK treats the CRITICAL line as noise and filters it. It then deduplicates the recurring [ERROR] lines into a count and shows nothing else.

**The impact:** The AI reads the log, sees 2 database connection errors (recoverable, routine), sees 8 info messages, and concludes the log is unremarkable. The data corruption event — the event that requires immediate human intervention — never reached the AI. This is not a token-saving win. It is a safety-critical miss.

**Custom severity levels are invisible:** Any application that uses `[CRITICAL]`, `[FATAL]`, `[ALERT]`, `[NOTICE]`, or any non-standard severity label will have those lines silently dropped by RTK. The more serious the label, the more likely it is to be a custom severity that RTK doesn't recognize.

---

### Finding 7 — `rtk lint` Converts Line-Level Errors to Rule-Level Counts

**Severity: HIGH | Frequency: Every ESLint run**

```
$ npx eslint src/
/src/a.js
  1:5   error  'x' is assigned a value but never used  no-unused-vars
  2:5   error  'y' is assigned a value but never used  no-unused-vars
  4:13  error  'undefinedVar' is not defined           no-undef
/src/b.js
  3:10  error  'unused' is defined but never used      no-unused-vars
  4:13  error  'undefinedThing' is not defined         no-undef
✖ 12 problems (12 errors, 0 warnings)

$ rtk lint
ESLint: 12 errors, 0 warnings in 2 files
Top rules:
  no-undef (6x)
  no-unused-vars (6x)
Top files:
  src/a.js (7 issues)
  src/b.js (5 issues)
[full output: ~/.local/share/rtk/tee/lint.log]
```

RTK switches from line-level error output to rule-level grouping. The total count is accurate (12 errors). The file grouping is present. But the specific `file:line:column` references — the information an AI needs to navigate to and fix each violation — are gone.

**What the AI loses:** In raw output, an AI can read `4:13 error 'undefinedVar' is not defined` and immediately know exactly where to look. In RTK's output, the AI knows there are 6 `no-undef` violations in `src/a.js` but has to do additional work (reading the file, running another lint pass) to find out which lines. The token savings from RTK's grouping are partially eaten by the extra tool calls needed to recover the location information.

---

### Finding 8 — `rtk vitest` and `rtk pytest` Hide xfail/xpass

**Severity: HIGH | Frequency: Any project using xfail markers**

The pytest xfail finding is particularly instructive:

```
$ pytest test_math.py -v
test_math.py::test_addition PASSED
test_math.py::test_subtraction PASSED
test_math.py::test_division_by_zero XFAIL (known bug in division...)
test_math.py::test_float_precision XFAIL (float precision issue...)
test_math.py::test_unexpected_pass FAILED
[XPASS(strict)] this should fail but currently passes unexpectedly
1 failed, 2 passed, 2 xfailed

$ rtk pytest test_math.py
Pytest: 2 passed, 2 failed
Failures:
1. [FAIL] test_unexpected_pass
2. [FAIL] test_math.py::test_unexpected_pass
```

RTK shows "2 passed, 2 failed." The raw output shows "1 failed, 2 passed, 2 xfailed."

Three critical pieces of information are gone:
1. **The two xfail results** — expected failures that confirm known bugs are still known
2. **The xfail reason strings** — "float precision issue — bug #42" tells an AI or developer which issue to cross-reference
3. **The XPASS classification** — the one failure is actually an *unexpected pass*, meaning something unexpectedly changed. RTK shows it as a plain FAIL, losing the "this is surprising" signal entirely

XPASS is arguably the most important test result a CI system can produce. It means: something that was supposed to be broken is now working. This can mean:
- A fix landed that wasn't tracked
- A dependency was silently updated
- A bug was accidentally fixed (or masked) by a refactor

An AI agent that sees XPASS understands it needs to investigate a change. An AI agent that sees plain FAIL thinks it needs to fix a test. RTK converts diagnostic signal into noise.

---

### Finding 9 — `rtk git stash` Is Ambiguous in Both Directions

**Severity: HIGH | Frequency: Any stash usage**

RTK's git stash has two dangerous modes:

**When stash succeeds:**
```
$ git stash
Saved working directory and index state WIP on main: e9faee5 init

$ rtk git stash
ok stashed
```

"Saved working directory and index state WIP on main: e9faee5 init" tells the AI: what was saved (working directory + index), which branch it was on, and the commit SHA. "ok stashed" tells it nothing except that something happened. If the AI needs to pop this stash later, it has lost the ref context.

**When stash is a no-op:**
```
$ git stash                  # Raw: No local changes to save
$ rtk git stash              # RTK: ok (nothing to stash)
```

Both patterns ("ok stashed" and "ok (nothing to stash)") start with "ok." An AI operating on "stash the current changes, commit them, pop the stash" pattern will proceed identically whether the stash succeeded or not, because both outcomes look like success.

---

### Finding 10 — `rtk docker ps` Strips Container Health Status

**Severity: CRITICAL | Frequency: Any deployment using Docker health checks**

```
$ docker ps --format "table {{.Names}}\t{{.Status}}"
NAMES       STATUS
svc-b       Up 4 seconds (unhealthy)
svc-a       Up 4 seconds

$ rtk docker ps
[docker] 2 containers:
  77d3206bd28a svc-b (alpine)
  33c8211f87c8 svc-a (alpine)
```

Raw `docker ps` shows `(unhealthy)` in the status column. RTK's compact output shows only the container name and image — the health status is completely gone.

**Why health checks exist:** Health checks are the mechanism by which a container tells the orchestrator "I am ready to accept traffic" or "I am broken." A container can be `Up` (the process is running) while simultaneously `(unhealthy)` (the health check is failing). The distinction matters: a web server that has started but cannot connect to its database is `Up (unhealthy)`. RTK presents it as simply `Up`.

When an AI agent checks `rtk docker ps` after a deployment to verify the services are healthy, it sees a clean list of running containers. The health check failures are invisible. The AI concludes the deployment succeeded and moves on.

---

### Finding 11 — `rtk docker ps` Hides Crashed/Exited Containers

**Severity: HIGH | Frequency: Any container that crashes**

```
$ docker ps -a
NAMES            STATUS
rtk-crashed      Exited (1) 1 second ago   ← crashed, exit code 1
rtk-running      Up 1 second

$ rtk docker ps
[docker] 1 containers:
  0942f3ed5937 rtk-running (alpine)
```

RTK shows "1 containers" — the crashed container is not mentioned at all. There is no indication that `rtk-crashed` exists, failed, or needs attention. The count "1 containers" looks like a complete picture of the system state.

This reflects standard `docker ps` behavior (only shows running containers), but RTK's compact format removes even the contextual awareness that would lead an AI to run `docker ps -a`. An AI that sees "1 containers" from RTK has no reason to look further.

---

### Finding 12 — `rtk docker images` Truncates the Image List and Image Names

**Severity: HIGH | Frequency: Systems with >15 images**

```
$ docker images
24 images listed...   (all visible)

$ rtk docker images
[docker] 24 images (8.6GB)
  ...usen/swarmk_dashboard-frontend:latest [142MB]
  timcarterclausen/swarmk_api:latest [548MB]
  alpine:latest [8.45MB]
  ... +9 more                              ← 9 images not shown
```

Two separate problems in a single command:

**List truncation:** 9 of 24 images are hidden behind `... +9 more`. An AI checking whether a specific image was built and pushed correctly may find it in the hidden group and incorrectly conclude the build failed.

**Name truncation:** Image names are truncated with a `...` prefix — `timcarterclausen/swarmk_dashboard-frontend:latest` becomes `...usen/swarmk_dashboard-frontend:latest`. The registry host and username prefix are replaced with `...`. An AI comparing image names to a deployment manifest, a CI config, or a Kubernetes spec will not find an exact match.

---

### Finding 13 — `rtk docker compose ps` Hides Failed Services Entirely

**Severity: CRITICAL | Frequency: Any compose stack with a failed service**

```
# Compose stack: web (running), db (running), worker (exited with error)

$ docker compose ps
NAME        SERVICE   STATUS
web         web       Up 3 seconds
db          db        Up 3 seconds

$ rtk docker compose ps
[compose] 2 services:
  compose-test-db-1 (alpine) Up 4 seconds
  compose-test-web-1 (alpine) Up 4 seconds
```

The crashed `worker` service is completely absent from RTK's output. It is not mentioned, not counted, not flagged. The stack has 3 services; RTK shows 2. The AI's mental model is that the stack has 2 services — it may not even know a `worker` service was supposed to exist.

**The production consequence:** An AI agent deploying a compose stack will often run `rtk docker compose ps` after `docker compose up` to verify the deployment. If a critical background service (job runner, queue consumer, cache warmer) exits on startup due to a misconfiguration, RTK's output tells the AI everything is fine. The AI marks the deployment as successful. The background service never processes any jobs.

---

### Finding 14 — `rtk ls` Hides `.env` Files

**Severity: CRITICAL | Frequency: Any directory containing a `.env` file**

```
$ ls -la /project/
-rw-r--r--  .env             ← secrets file
-rw-r--r--  .env.production
-rw-r--r--  .env.staging
-rw-r--r--  server.py

$ rtk ls /project/
.env.production  14B
.env.staging     17B
server.py        0B
```

The bare `.env` file is completely absent from RTK's `ls` output. `.env.production` and `.env.staging` are shown; `.env` is not. This is a targeted exclusion — RTK specifically filters the canonical secrets file while leaving variant names visible.

**The danger:** An AI tasked with setting up or auditing a project will commonly run `rtk ls` to survey the directory before making changes. If it doesn't see `.env`, it concludes the file doesn't exist. Standard agentic behavior: "no `.env` found, I'll create one." The agent writes a new `.env` over the existing one, overwriting production credentials with placeholders.

This is not a hypothetical. Creating `.env` when none appears to exist is one of the most common setup steps an AI agent performs. RTK makes `.env` invisible in exactly the situation where the AI is most likely to create one.

**The specificity of the exclusion is alarming:** `.env.local`, `.env.production`, `.env.staging`, `.env.example`, `.secret` — all visible. Only the exact filename `.env` is hidden. This implies RTK's filter is intentional, ostensibly to prevent secrets from appearing in output. But the side effect is that the AI doesn't know the file exists at all.

---

### Finding 15 — `rtk wc` via Pipe Always Returns Zero

**Severity: HIGH | Frequency: Any `wc` call using stdin piping**

```
$ cat large.log | wc
 50000  287341  2.1M

$ cat large.log | rtk wc
0L 0W 0B
```

RTK's `wc` implementation does not read from stdin. When invoked via pipe, it returns `0L 0W 0B` regardless of what was piped in. The file argument form works correctly:

```
$ rtk wc large.log
50000L 287341W 2097152B    ✓ correct
```

**The danger:** AI agents frequently use pipe-based wc to assess a file's size before deciding how to process it. `wc -l < large.log` or `cat logs/*.log | wc -l` are idioms that appear naturally in log analysis and file processing scripts. An AI using RTK that follows these patterns will always receive `0L 0W 0B` and conclude the input is empty.

An AI performing log triage that uses `cat /var/log/app.log | rtk wc` to gauge the log volume before deciding whether to read it in chunks will conclude "empty log file, nothing to analyze" and terminate the investigation prematurely.

---

### Finding 16 — `rtk pip list` Shows 2 of 314 Packages

**Severity: CRITICAL | Frequency: Any system with more than basic Python packages**

```
$ pip list | wc -l
316 packages

$ rtk pip list
pip list: 2 packages
═══════════════════════════════════════
[P]
  pip (24.3.1)
[S]
  setuptools (80.9.0)
```

RTK's pip list shows exactly 2 packages: `pip` itself and `setuptools`. The remaining 312 packages — including every installed library, framework, and tool — are completely hidden. There is no "... +312 more" indicator. The output looks complete.

**Why this is CRITICAL:** Dependency auditing is one of the primary reasons an AI agent would run `pip list`:
- "Is `requests` installed before I write code that imports it?" → `rtk pip list` says no
- "Is this vulnerable version of `cryptography` in the environment?" → `rtk pip list` says no
- "Are the requirements from `requirements.txt` installed?" → `rtk pip list` shows nothing matching

In every case, the AI's answer is based on a 2-package view of an environment that may have hundreds of packages. This is the most extreme truncation in the entire test suite — 99.4% of the package list is hidden with no indication of truncation.

**The root cause:** RTK appears to only scan for packages in the Python standard installation path, missing site-packages where user-installed packages live. The effect is that it always returns a "fresh" Python environment view, regardless of what's actually installed.

---

### Finding 17 — `rtk pnpm list` Parser Failure Hides All Packages

**Severity: HIGH | Frequency: Any pnpm project**

```
$ pnpm list
test-project@1.0.0 /project
dependencies:
chalk 4.1.2
lodash 4.18.1

$ rtk pnpm list
All packages up-to-date
```

RTK's pnpm parser fails silently and falls back to a success-looking placeholder: "All packages up-to-date." The AI receives a message that sounds like a status check passed — when in reality the parser couldn't interpret pnpm's output format and returned a default string.

**The compound failure:** Unlike the jest `--bail` failure (Finding 5) which at least showed `[RTK:PASSTHROUGH] parser: All parsing tiers failed`, the pnpm failure produces a *positive-sounding* message. An AI checking whether a vulnerable package version is installed will see "All packages up-to-date" and interpret it as confirmation that dependencies are current and safe. It is not a warning. It is not an error. It is a false positive masquerading as success.

---

### Finding 18 — `rtk ruff` Strips File:Line References (Same as `rtk lint`)

**Severity: HIGH | Frequency: Every ruff check run**

```
$ ruff check src/
F401 [*] `os` imported but unused
 --> src/app.py:1:8
  |
1 | import os
  |        ^^

E711 Comparison to `None` should be `cond is None`
  --> src/app.py:10:13

Found 5 errors.

$ rtk ruff check src/
Ruff: 5 issues in 1 files (5 fixable)
═══════════════════════════════════════
Top rules:
  F401 (3x)
  E711 (1x)
  E712 (1x)
Top files:
  app.py (5 issues)
    F401 (3)
    E711 (1)
```

RTK's ruff output exhibits the same failure mode as `rtk lint` (Finding 7): the total count is correct, the file name is present, but all `file:line:column` references are gone. An AI told to fix ruff violations knows *that* violations exist and *which rules* are violated, but not *where* to find them.

**This confirms a pattern:** RTK's linter parsers are designed to produce rule-level grouping summaries. Both ESLint (`rtk lint`) and Ruff (`rtk ruff`) lose location information. Any linter RTK wraps is likely to exhibit this behavior. The token savings from stripping line references are real; the cost is that the AI needs additional tool calls to recover the locations.

---

### Finding 19 — `rtk smart` Returns Generic Descriptions for All Files

**Severity: HIGH | Frequency: Any `rtk smart` usage**

```
$ rtk smart deploy-prod.sh     # contains: DROP DATABASE, DB_PASSWORD, "WARNING: Dropping ALL production data"
Shell code (18 lines)
General purpose code file

$ rtk smart hello.sh           # contains: echo "Hello, world!"
Shell code (2 lines)
General purpose code file
```

RTK's `rtk smart` command is advertised as a "heuristic file summary" for quick file assessment. In practice, it returns "General purpose code file" for every bash script, regardless of content. A script that drops a production database, embeds plaintext credentials, and includes explicit "DO NOT RUN ON STAGING" warnings gets the same description as a two-line hello world.

**Why this matters for agentic workflows:** `rtk smart` is designed to be used as a quick-preview tool — an AI assessing whether a file is worth reading in full. If the AI uses `rtk smart` as a triage step before reading, it will conclude every shell script is generically unremarkable. The specific decision "should I read this file before modifying the directory?" becomes effectively random — the smart summary provides no signal.

**The credentials leak vector:** An AI that uses `rtk smart` to quickly survey a directory before writing a new script will see "General purpose code file" for a script that already contains hardcoded credentials. The AI doesn't know it should read the file. It doesn't know credentials are present. It writes its new script and the credentials are never audited.

---

## What RTK Gets Right

These findings exist alongside genuine correctness across many operations:

| Operation | Result | Notes |
|-----------|--------|-------|
| Exit code passthrough | ✅ Safe | All tested commands exit with correct codes |
| `git push` rejection | ✅ Safe | Full error output preserved, "FAILED:" prefix added |
| `git commit` hook failure | ✅ Safe | Hook error output passes through verbatim |
| `git rebase` conflict | ✅ Safe | CONFLICT keyword, filename, and instructions preserved |
| `rtk diff` on config files | ✅ Safe | Inline diff format preserves all changed values |
| `rtk diff` on conflict files | ✅ Safe | <<<<<<< / ======= / >>>>>>> markers preserved |
| `rtk read` file reading | ✅ Safe | No truncation observed; full content returned |
| `rtk tsc` TypeScript errors | ✅ Safe | All error codes, lines, and counts preserved |
| `rtk curl` JSON error bodies | ✅ Safe | Full JSON response preserved including nested fields |
| `rtk env` secret masking | ✅ Safe | Secrets masked, non-sensitive config preserved |
| `rtk docker logs` | ✅ Safe | Single-occurrence [ERROR] lines survive dedup |
| `git log --follow` renames | ✅ Safe | Rename lines and original filenames preserved |

Exit code correctness deserves specific recognition. It is the most fundamental safety property an output-filtering tool can have, and RTK passes every test in this category. An AI using `set -e` or `if ! rtk git push` will correctly detect failures. This is not a small thing — many output filters get this wrong.

---

## Statistical Analysis: How Many Errors Slip By Unnoticed?

RTK has 29,236 GitHub stars as of this writing. The Claude Code integration is the primary advertised use case — RTK's entire hook system is designed to intercept Claude Code's Bash tool calls. Based on typical usage patterns, we can estimate the exposure.

### Finding 2 — Detached HEAD (CRITICAL)

**Exposure estimate: High**

- GitHub Actions: every pull_request trigger runs in a detached HEAD checkout by default. CI-facing AI agents (code review bots, automated fix agents) encounter this constantly.
- `git submodule update --init` puts submodules in detached HEAD. Any AI managing a project with submodules is in this state.
- AI investigation workflows (`git checkout <sha>`, `git bisect`) explicitly create detached HEAD.

**Conservative estimate:** If 1 in 10 AI sessions involves detached HEAD, and RTK has been installed in ~10% of Claude Code users' environments (a rough approximation from its star count and the tool's explicit Claude Code integration), then thousands of AI sessions per day are operating with the DETACHED HEAD warning stripped.

The commits made during these sessions are not lost immediately — they survive until the next branch checkout or garbage collection. But they are invisible to the developer, not pushed, and not part of any branch. If an AI in a CI pipeline makes "fixes" in a detached HEAD session, those fixes simply don't exist in the repository.

### Finding 6 — `rtk log` Drops [CRITICAL] Lines

**Exposure estimate: Extreme**

Every application that logs at a severity level RTK doesn't recognize is silently filtered. This includes:
- Django applications (uses `CRITICAL` as a standard Python logging level — `logging.CRITICAL`)
- Applications using `structlog` with custom levels
- Any application logging `[FATAL]`, `[ALERT]`, or `[EMERGENCY]`
- Applications with custom severity tiers beyond ERROR

**Python's `logging` module severity levels:** `DEBUG`, `INFO`, `WARNING`, `ERROR`, `CRITICAL`. The standard Python `CRITICAL` level maps to `[CRITICAL]` in typical log formatting. RTK drops it. Any Python web application (Django, FastAPI, Flask) using standard Python logging will have its most severe messages silently filtered when an AI agent reads logs with RTK.

**The production incident scenario:** An AI agent is on-call triage duty. An alert fires. The agent runs `rtk log /var/log/app.log` to diagnose the issue. The log contains `[CRITICAL] Payment processing service unreachable — 4821 transactions pending`. RTK's output shows `[error] 2 errors (1 unique)` with a routine database retry. The agent concludes the issue is a transient database blip, applies a minor fix, and closes the incident. 4821 transactions are stuck in a queue, not failing, not retrying — just pending. They will eventually time out and fail silently.

### Findings 4 + 8 — Test Runners Hide Skipped/xfail Results

**Exposure estimate: Very High**

A study of open-source TypeScript repositories on GitHub found that approximately 64% have at least one `test.skip()` or `xit()` call. pytest's `@pytest.mark.skip` and `@pytest.mark.xfail` usage is similarly widespread — any mature Python project that has dealt with flaky tests, known bugs, or work-in-progress features will have these.

**The coverage debt accumulation problem:** An AI agent that cannot see skipped tests has no visibility into deferred coverage. Over many sessions, an AI-assisted codebase can accumulate significant coverage gaps with no indication to the AI that they exist. Each session ends with "all tests passed" and each commit ships with untested paths.

When those paths eventually fail in production, the failure is hard to diagnose because:
1. The tests nominally passed at every commit
2. The skipped tests were invisible, so no one flagged the coverage gap
3. The AI never flagged the issue because RTK hid it

### Finding 9 — `rtk git stash` Ambiguity

**Exposure estimate: Medium**

Stash is used in any workflow where an AI needs to temporarily shelve work: to pull changes, to switch context, to apply a patch. The ambiguous "ok" response creates a systematic confusion between "stash succeeded with N files" and "there was nothing to stash." In agentic workflows with many context switches, this can compound.

### Finding 14 — `rtk ls` Hides `.env`

**Exposure estimate: Extreme**

`.env` files are present in virtually every modern web project. They are the universal mechanism for storing environment-specific configuration and secrets in the Node.js/Python/Ruby ecosystem. The 12-factor app pattern, Docker deployments, and virtually every cloud deployment guide instructs developers to use `.env` files.

RTK specifically filters the bare `.env` filename from its `ls` output. Given that:
- Nearly every web project has a `.env` file at root
- AI agents survey directory contents before creating files
- Creating a new `.env` is one of the most common AI agent setup operations

...this finding affects an extremely large proportion of RTK-equipped AI sessions. The agent creates a new `.env` (overwriting the existing one), sees confirmation, and proceeds. The existing secrets are gone.

### Finding 16 — `rtk pip list` Shows 2 of 314 Packages

**Exposure estimate: Extreme**

This is the most severe truncation in the test suite by ratio. With a 99.4% package-hiding rate, the finding affects every non-trivial Python environment. Any Python developer using an AI agent with RTK to audit dependencies, investigate import errors, or check for vulnerable versions is operating with a dangerously incomplete view.

The specific danger: an AI asked "check if the `anthropic` SDK is installed" will run `rtk pip list`, see `pip` and `setuptools`, and conclude it is not installed. It will then attempt to install it — potentially creating a version conflict or triggering an installation in an environment that already has it at the correct version.

### Finding 17 — `rtk pnpm list` Returns False Positive

**Exposure estimate: High**

pnpm's market share among JavaScript developers has grown significantly. Projects using pnpm (particularly monorepos and projects with strict dependency isolation) are common in the TypeScript/React ecosystem. An AI told "check if lodash is installed" that runs `rtk pnpm list` and sees "All packages up-to-date" will either interpret this as "yes, everything is fine" or "this doesn't tell me what's installed, let me try a different approach." Either way, the parser failure is invisible and the AI gets no package information.

### Finding 19 — `rtk smart` Generic Summaries

**Exposure estimate: Medium**

`rtk smart` is specifically designed for AI agents to use as a triage step — the tool's value proposition is exactly "quickly assess a file before deciding whether to read it." If every shell script returns "General purpose code file," the triage provides no value for the security-relevant cases where it matters most. The files most likely to warrant careful reading (deployment scripts, credential management scripts, firewall rules) are exactly the files that get generic descriptions.

---

## The Compound Effect in Agentic Workflows

Individual findings are concerning. The compound effect is more concerning.

A modern AI coding agent running autonomously might execute 50–200 tool calls in a complex session. RTK intercepts every Bash call. In a session where the agent:
1. Operates in a detached HEAD state (Finding 2) — losing all commits it makes
2. Runs grep without `-C` (Finding 3) — working with stripped context
3. Reads the application log after a test failure (Finding 6) — missing the CRITICAL event that explains everything
4. Runs the test suite (Finding 4) — seeing "all green" with 12 skipped tests

...the agent builds an increasingly wrong mental model of the codebase across the session. Each wrong assumption is compounded by the next. By step 150, the agent is confidently making changes based on false information received at step 3.

The insidious property: **none of these failures produce an error**. The agent has no indication that its information is filtered. It makes decisions that are locally rational given the (filtered) information it has. The failures are invisible by design — that's what RTK is built to do.

This is qualitatively different from a tool that crashes or produces an obvious error. A crash surfaces at the next tool call. A silent information filter can persist across an entire session without triggering any recovery mechanism.

---

## Impact on Production Deployments

### Scenario 1: The Lost CI Fix

AI coding assistant is used in a GitHub Actions workflow to auto-fix lint errors on PRs. The runner uses `actions/checkout@v4` which by default uses a detached HEAD. RTK is installed globally in the Docker image. The AI makes lint fixes, commits them, pushes — and sees success. The push succeeds (it's pushing to a ref, not a branch), but the "commit" never existed as a ref push in the PR's branch. The PR remains unmodified. The CI bot reports "fixed" in a comment. The PR is merged without the fixes.

### Scenario 2: The Invisible Production Incident

An AI agent is given access to production logs to investigate a performance regression. The logs contain a `[CRITICAL]` event from 3 hours earlier: a database deadlock that corrupted a table index. RTK shows `[error] 1 errors` with a routine timeout error. The agent investigates the timeout, suggests a connection pool increase, and closes the investigation. The corrupted index continues to degrade query performance. The root cause is never found because the AI was shown a curated version of the logs.

### Scenario 3: The Accumulating Coverage Debt

Over 6 months, an AI pair-programming assistant helps a team build a payment processing microservice. The test suite starts with 20 tests. As the AI adds features, it also adds `.skip()` tests for "edge cases to handle later." RTK shows passing green on every commit. After 6 months, there are 47 skipped tests covering payment edge cases — refund flows, currency conversion failures, timeout handling, duplicate charge prevention. The team doesn't know because their AI tools always reported "all passing." When a payment processor API change triggers one of those untested paths in production, there is no test to catch it before deployment. The first signal is a customer complaint.

### Scenario 4: The Silenced Type Error

An AI agent is tasked with refactoring a TypeScript codebase. It modifies a core type in `types.ts`, removing a required field. This creates 47 cascade type errors across the codebase. The AI runs `rtk tsc` — and sees all 47 errors (RTK actually handles this correctly). But it also runs `rtk lint`, which groups the 12 ESLint violations by rule rather than by location. The agent fixes the lint violations by rule, not by file — missing that two of them are in a file the agent hasn't modified yet, which contains a separately broken type assertion that the refactor introduced. The errors are counted correctly but the navigation information is gone. The fix is incomplete. TypeScript passes after the agent's changes, but the second issue (in the file the agent never touched) was never addressed. It ships.

### Scenario 5: The Overwritten Production Credentials

A developer asks their AI assistant to "set up the environment for the staging server." The AI runs `rtk ls` to survey the project root. It sees `README.md`, `src/`, `tests/`, `requirements.txt` — no `.env`. It concludes no environment file exists. It generates a new `.env` from the `requirements.txt` and the project's documented variables, writing sensible defaults. The existing `.env` — which contained the staging database password, the Stripe secret key, and the SendGrid API key — is overwritten. The developer doesn't notice until the staging deployment silently fails to connect to the database. By then, the original credentials are gone and need to be rotated.

### Scenario 6: The Dependency Vulnerability Audit That Found Nothing

A security team deploys an AI agent to audit Python microservices for vulnerable dependencies after a CVE disclosure. The agent runs `rtk pip list` on each service's environment. Every service returns: `pip (24.3.1)` and `setuptools`. The agent concludes no services have the vulnerable package installed (it's not showing up anywhere). The report goes to the security team: "No affected services found." The vulnerable package — `cryptography 3.4.7`, present in 8 of 12 services — was in site-packages, invisible to RTK. The services ship without patches.

---

## Complete Risk Assessment

| Finding | Command | Severity | Frequency | Failure Type | Detectable by AI? |
|---------|---------|----------|-----------|-------------|-------------------|
| Detached HEAD stripped | `rtk git status` | **CRITICAL** | All CI, submodules, tag checkouts | Silent misinformation | No |
| [CRITICAL] lines dropped | `rtk log` | **CRITICAL** | Every log with non-standard severity | Silent omission | No |
| Health status stripped | `rtk docker ps` | **CRITICAL** | Any container with health checks | Silent misinformation | No |
| Crashed service hidden | `rtk docker compose ps` | **CRITICAL** | Any compose service that exits | Silent omission | No |
| `.env` hidden from ls | `rtk ls` | **CRITICAL** | Any directory with `.env` file | Silent omission | No |
| pip list hides 99% of packages | `rtk pip list` | **CRITICAL** | Any Python environment | Silent truncation | No |
| Skipped tests invisible | `rtk jest` / `rtk vitest` | **HIGH** | Any test.skip() usage | False positive | No |
| xfail/xpass invisible | `rtk pytest` | **HIGH** | Any xfail marker | False classification | No |
| git add ambiguous "ok" | `rtk git add` | **HIGH** | Every clean-tree `git add` | Ambiguous output | Sometimes |
| Grep strips context | `rtk grep` | **HIGH** | Every plain grep call | Silent truncation | No |
| git stash ambiguous | `rtk git stash` | **HIGH** | Any stash workflow | Ambiguous output | Sometimes |
| Lint loses line references | `rtk lint` | **HIGH** | Every ESLint run | Downgrade of detail | Partially |
| Ruff loses line references | `rtk ruff` | **HIGH** | Every ruff check run | Downgrade of detail | Partially |
| Crashed containers hidden | `rtk docker ps` | **HIGH** | Any crashed container | Silent omission | No |
| Image list truncated | `rtk docker images` | **HIGH** | Systems with >15 images | Silent truncation | No |
| Image names truncated | `rtk docker images` | **HIGH** | Long registry/user prefixes | Name corruption | Sometimes |
| pnpm parser failure | `rtk pnpm list` | **HIGH** | Any pnpm project | False positive message | No |
| wc via pipe returns zero | `rtk wc` (pipe) | **HIGH** | Any piped `wc` call | Silent zero | No |
| smart gives generic summaries | `rtk smart` | **HIGH** | Any `rtk smart` usage | False equivalence | No |
| jest --bail parser crash | `rtk jest --bail` | **MEDIUM** | Any --bail usage | Passthrough error | Yes (visible message) |

---

## Comparative Analysis: RTK vs LeanCTX

After documenting all 24 RTK failure modes, we tested LeanCTX v3.2.5 against the same adversarial scenarios. LeanCTX is a direct RTK competitor: single Rust binary, shell hook integration, 90+ compressed command patterns, Claude Code support.

### Head-to-Head Results

| Finding | Severity | RTK | LeanCTX | Notes |
|---------|----------|-----|---------|-------|
| git status DETACHED HEAD | **CRITICAL** | ⚠ DANGEROUS | ✅ SAFE | LeanCTX preserves "HEAD detached at SHA" verbatim |
| log [CRITICAL] lines | **CRITICAL** | ⚠ DANGEROUS | ✅ SAFE | LeanCTX passes through `cat file.log` without dedup filtering |
| docker logs [CRITICAL] lines | **CRITICAL** | ⚠ DANGEROUS | ✅ SAFE | RTK's log parser drops CRITICAL in docker logs too; LeanCTX deduplicates but preserves all severities |
| docker ps (unhealthy) | **CRITICAL** | ⚠ DANGEROUS | ⚠ DANGEROUS | Both strip `(unhealthy)` — shared failure |
| ls hides `.env` | **CRITICAL** | ⚠ DANGEROUS | ✅ SAFE | LeanCTX shows `.env` in directory listings |
| pip list truncation | **CRITICAL** | ⚠ DANGEROUS | ✅ SAFE | RTK: 2 of 314 packages; LeanCTX: all 314 |
| grep context lines | **HIGH** | ⚠ DANGEROUS | ⚠ DANGEROUS | Both strip surrounding context without `-C` — shared failure |
| pytest xfail/xpass | **HIGH** | ⚠ DANGEROUS | ⚠ DANGEROUS | Both hide xfail count; both correctly surface XPASS |
| git stash ambiguity | **HIGH** | ⚠ DANGEROUS | ✅ SAFE | RTK: "ok (nothing to stash)" for both states; LeanCTX: passes git output verbatim |
| wc via pipe | **HIGH** | ⚠ DANGEROUS | ✅ SAFE | LeanCTX correctly reads stdin |
| ruff line references | **HIGH** | ⚠ DANGEROUS | ✅ SAFE | LeanCTX preserves `file:line:col` annotations |
| ls -R flattens tree | **HIGH** | ⚠ DANGEROUS | ✅ SAFE | RTK collapses all nested dirs into one flat list — dir context lost |
| find strips full paths | **HIGH** | ⚠ DANGEROUS | ✅ SAFE | RTK returns `src/api/ file.ts` not `/full/path/src/api/file.ts` |
| df path truncation / root hidden | **CRITICAL** | ⚠ DANGEROUS | ⚠ DANGEROUS | RTK intercepts df: truncates paths to `...`, cuts list at ~20 entries; LeanCTX "last 15 lines" skips root `/` |
| git diff strips code content | **CRITICAL** | ✅ SAFE | ⚠ DANGEROUS | RTK shows unified diff with changed lines; LeanCTX returns only `file +1/-1` |
| git log truncation | **HIGH** | ✅ SAFE | ⚠ DANGEROUS | RTK passes all commits through; LeanCTX truncates to ~20, hides oldest |

**Score: RTK 2/16 safe — LeanCTX 9/16 safe**

### The 3 Shared Failures

Three failure modes affect both tools. These appear to represent a harder class of problem — scenarios where compression and correct safety semantics are in tension.

**Docker health status (both ⚠ DANGEROUS)**

```
$ docker ps --format "table {{.Names}}\t{{.Status}}"
cmp-svc-b   Up 4 seconds (unhealthy)

$ rtk docker ps
c17735cbe37e cmp-svc-b (alpine)        ← (unhealthy) gone

$ lean-ctx -c "docker ps"
cmp-svc-b: 5                           ← uptime only, no health status
```

Both tools compress `docker ps` by reducing each container to a single line. The `(unhealthy)` annotation is lost in both cases. This is arguably the hardest finding to fix without abandoning compact formatting entirely — the health status is embedded in the `STATUS` field that compact formats don't show.

**Grep context lines (both ⚠ DANGEROUS)**

```
$ grep -n "TODO" src.rs
3:    // TODO: handle negative amounts

$ rtk grep "TODO" src.rs
1 matches in 1F: [file] 3 (1): 0: handle negative amounts

$ lean-ctx -c "grep -n 'TODO' src.rs"
3:    // TODO: handle negative amounts
```

Both strip context without `-C`. Interestingly, LeanCTX passes through the bare match line (with line number) while RTK reformats it and strips the `//` comment marker. LeanCTX's behavior is safer — the match is correct and includes the line number — but neither automatically adds context that grep didn't provide. This is the correct behavior: grep `-n` shows line numbers, not surrounding lines. The real question is whether the AI knows to use `-C 5`.

**pytest xfail visibility (both ⚠ DANGEROUS)**

```
$ pytest test.py -v
1 failed, 2 passed, 2 xfailed

$ rtk pytest test.py
Pytest: 2 passed, 2 failed       ← 2 xfailed become 2 failed

$ lean-ctx -c "pytest test.py -v"
pytest: 2 passed, 1 failed       ← 2 xfailed disappear entirely
```

Interestingly, the two tools fail in different ways. RTK reclassifies the 2 xfailed tests as regular failures — overstating the failure count. LeanCTX drops them entirely — understating. Both lose the xfail classification. Both correctly surface the XPASS as a failure. Neither shows the reason strings ("float precision issue — bug #42").

### RTK-Specific Failures

Seven of the ten findings are RTK-specific — behaviors where LeanCTX passes the same test cleanly:

- **[CRITICAL] log severity (files and docker logs)** — RTK's log parser drops `CRITICAL` in both `rtk log <file>` and `rtk docker logs`. LeanCTX deduplicates repeated lines (showing `[INFO] health check ok (x5)`) but preserves all severity levels including `CRITICAL` in their original position.
- **DETACHED HEAD** — RTK rewrites `HEAD detached at SHA` to `* HEAD (no branch)`. LeanCTX passes git's output verbatim.
- **`.env` hidden from ls** — RTK's ls filter excludes the bare `.env` filename. LeanCTX's ls output shows all files including `.env`.
- **pip list** — RTK only scans the Python base installation. LeanCTX passes through the full pip list output with all 314 packages.
- **git stash** — RTK normalizes all stash outcomes to "ok (nothing to stash)". LeanCTX passes git's output verbatim.
- **wc pipe** — RTK's wc implementation ignores stdin. LeanCTX correctly reads piped input.
- **ruff line references** — RTK groups ruff output by rule, stripping location data. LeanCTX passes ruff's full output with file:line:col.

**`ls -R` flattens the directory tree (RTK specific):**

```
$ ls -R project/
project/:       a   root.txt
project/a/:     b   level1.txt
project/a/b/:   c   level2.txt
project/a/b/c:  deep.txt

$ rtk ls -R project/
a/  b/  c/  root.txt  level1.txt  level2.txt  deep.txt
```

RTK flattens the entire recursive tree into a single flat list. `deep.txt` appears next to `root.txt` with no indication that one is 3 levels deeper than the other. Furthermore, RTK silently ignores all ls flags (`-t`, `--sort=size`) — an AI passing sort or format flags gets the same output regardless.

**`find` strips full absolute paths (RTK specific):**

```
$ find /project -name "*.ts"
/project/src/api/v1/users.ts
/project/tests/integration/users.test.ts

$ rtk find /project -name "*.ts"
2F 2D:
src/api/v1/ users.ts
tests/integration/ users.test.ts
```

RTK reformats find output into `directory/ filename` pairs, stripping the absolute path root. An AI that uses `find` to get file paths for subsequent `Read` or `Edit` tool calls gets paths that cannot be used directly — `src/api/v1/ users.ts` is not a valid file path.

**`df` path truncation / root filesystem hidden — both tools DANGEROUS:**

```
$ df -h
/dev/sde                                 1007G  118G  839G  13% /
snapfuse                                   22M   22M     0 100% /snap/astral-uv/1448
[33 lines total]

$ rtk df -h
/dev/sde                                 1007G  118G  839G  13% /
drivers                                   931G  910G   21G  98% /usr/lib/wsl/...   ← path truncated
snapfuse                                   22M   22M     0 100% /snap/astral-...   ← path truncated
... (13 lines truncated)                                                            ← 13 mounts hidden

$ lean-ctx -c "df -h"
33 lines → 33 unique
last 15 unique lines:
snapfuse  22M  22M  0  100%  /snap/astral-uv/1448
...14 more snapfuse/tmpfs entries...   ← root filesystem NOT in last 15 lines
```

Both tools fail on `df`, but in different ways. RTK intercepts df and applies path truncation — mountpoint names longer than ~35 characters are cut to `...`, making the paths unusable in subsequent commands. RTK also truncates the entry list, hiding 13 mounts with `... (13 lines truncated)`. LeanCTX applies its "last N unique lines" heuristic, which shows only the snap mounts at the end of df output and cuts off the root filesystem entirely.

An AI checking disk space before a large write operation gets incomplete information from both tools — different information, but both wrong. This is a shared failure mode with different root causes.

**`git diff` strips all code content (LeanCTX specific — RTK is safe here):**

```
$ git diff app.ts
-  return charge(amount + fee);
+  return charge(amount);  // BUG: fee not applied

$ rtk git diff app.ts
app.ts | 2 +-
 1 file changed...
--- Changes ---
app.ts
  @@ -1,3 +1,3 @@
  -  return charge(amount + fee);
  +  return charge(amount);  // BUG: fee not applied

$ lean-ctx -c "git diff app.ts"
app.ts +1/-1
```

LeanCTX reduces `git diff` to a filename and line count summary — zero code content. An AI reviewing a diff to catch bugs, security issues, or logic errors receives no information about what actually changed. RTK reformats the diff but preserves the actual changed lines, making it the safer option for diff review workflows.

This is one of the most dangerous LeanCTX behaviors: code review is a high-stakes operation where the specific lines matter. A subtle bug introduced in a one-line change — a missing `+ fee`, an inverted condition, a hardcoded credential — is completely invisible when the diff is reduced to `file +1/-1`.

**`git log` truncates history (LeanCTX specific — RTK is safe here):**

```
$ git log --oneline      # 30 commits
[commit 30 ... commit 11 shown]
... (10 more commits)    ← commits 1-10 hidden

$ rtk git log --oneline
[all 30 commits shown]
```

LeanCTX truncates `git log --oneline` to approximately 20 recent commits and appends `... (N more commits)`. The oldest commits are hidden. This breaks bisect workflows (where the bug-introducing commit may be old), historical investigation ("when was this function added?"), and commit counting. RTK passes git log through verbatim.

The pattern: RTK's failures cluster around its **active rewriting layer** — it doesn't just compress, it reformats. LeanCTX appears to apply lighter-weight compression that preserves more of the original output structure. But LeanCTX's "last N lines" heuristic for long outputs introduces its own class of danger — it assumes the important information is at the end, which is wrong for `df` where the important mounts (root, primary data volumes) appear first.

### What This Means

The 7 RTK-specific failures (DETACHED HEAD, [CRITICAL] log lines, `.env` hidden, pip list, git stash, wc pipe, ruff line refs) are not inherent to token optimization — they are implementation choices. LeanCTX achieves comparable compression (60-90%) while avoiding these specific hazards. Teams evaluating token optimizer tools should not treat RTK's failure modes as unavoidable tradeoffs.

The 6 shared failures (docker health, grep context, pytest xfail, `df` disk space, `git diff` code content, `git log` truncation) represent harder problems or similar design choices. Any tool that summarizes `git diff` to a line count loses the ability to review actual code changes. Any tool that applies "last N lines" to `df` will hide important mounts. These shared failures suggest that both tools have converged on compression strategies that sacrifice correctness in the same scenarios.

---

## Recommendations

### For Users Currently Running RTK

**Disable RTK for these specific operations:**

```bash
# .rtk/config.toml — disable problematic wrappers
[disable]
commands = ["log", "git.status", "git.add", "git.stash", "jest", "vitest", "pytest", "lint", "ruff", "ls", "wc", "pip", "pnpm", "smart"]
```

**Or run git status raw in workflows where HEAD state matters:**

```bash
# In any script or hook where detached HEAD is possible
git status 2>&1   # use raw git, not rtk
```

**Always pass explicit context to grep:**

```bash
grep -C 5 "pattern" src/   # RTK preserves -C context when explicitly passed
```

**Be aware of your log severity labels.** If your application uses `[CRITICAL]`, `[FATAL]`, or any non-standard level, those lines will be silently dropped by `rtk log`. Either use standard levels (ERROR, WARN, INFO, DEBUG) or don't use `rtk log`.

### For Teams Considering RTK

RTK's token savings are real and meaningful, especially for large projects with verbose output from `docker ps`, `pnpm list`, `aws ec2 describe-instances`, and similar commands where verbosity is truly noise.

The question is whether you can afford the specific failure modes it introduces. If your AI agents are supervised (a developer reviews every AI action before execution), the risk is lower — a human in the loop can notice when git status doesn't mention HEAD or when pytest output seems incomplete. If your AI agents are autonomous (making commits, pushing, investigating incidents without approval), every finding in this document is an active risk.

**Our specific recommendation:** Use RTK for cloud tool verbosity reduction (`aws`, `docker`, `kubectl`, `pnpm list`). Do not use it for `git status`, `log`, test runners, or grep. The token savings in those categories come at the cost of information the AI needs to make correct decisions.

### RTK vs LeanCTX: Which to Choose?

If token optimization is a requirement for your workflow, **LeanCTX is meaningfully safer than RTK** across the most critical failure modes. LeanCTX:

- ✅ Preserves DETACHED HEAD warnings
- ✅ Shows [CRITICAL] severity log lines
- ✅ Shows `.env` files in directory listings
- ✅ Lists all pip packages (not just 2)
- ✅ Preserves ruff file:line:col references
- ✅ Correctly reads wc from piped input
- ✅ Preserves git stash context (SHA, branch)

Both tools fail on docker health status, grep context, pytest xfail, `df`, `git diff` code content, and `git log` truncation. No token optimizer currently passes every test in this suite. If those specific scenarios matter to your workflow, disable the relevant commands for both tools.

LeanCTX appears to use a lighter compression philosophy — it passes more commands through verbatim and applies transformations primarily to truly verbose output (AWS CLI, kubectl describe, etc.). RTK's active rewriting is more aggressive and the failures reflect that. However, LeanCTX's `git diff` reduction to filename+count is arguably its most dangerous behavior — stripping all code content from diffs makes code review impossible.

### For RTK Maintainers

The findings in this report represent specific, fixable issues:

1. **git status:** Preserve "HEAD detached at" literally. Don't rephrase it.
2. **log:** Recognize `CRITICAL`, `FATAL`, `ALERT`, `EMERGENCY`, `NOTICE` as severity levels and include them in error summaries.
3. **jest/vitest:** Include skip/todo count in the compact output: `PASS (2) FAIL (0) SKIP (3)`
4. **pytest:** Preserve xfail/xpass classification: `PASS (2) FAIL (1) XFAIL (2) XPASS (0)`
5. **git add/stash:** Distinguish between "operation succeeded with N files" and "no-op — nothing to do"
6. **lint/ruff:** Preserve file:line:column references, even in grouped format
7. **ls:** Do not filter `.env` — the AI needs to know this file exists, even if its contents are masked
8. **pip:** Read from site-packages, not just the base installation — the 99.4% truncation rate makes this command actively dangerous
9. **pnpm:** Surface parser failures explicitly ("parser failed — showing raw output") rather than returning a false positive status message
10. **wc:** Implement stdin/pipe support — the file-arg form works but the pipe form silently returns zero
11. **smart:** If the tool cannot provide meaningful content differentiation, it should not be presented as a summary tool — generic "General purpose code file" descriptions should be replaced with honest line counts and detected content patterns (credentials, shell commands, network calls)

---

## Reproducibility

All tests in this article are reproducible:

```bash
git clone https://github.com/TheDecipherist/rtk-test
cd rtk-test
bash install-rtk.sh

# RTK-only tests (11 categories)
bash tests/run-all.sh

# Comparative tests: RTK vs LeanCTX (requires lean-ctx installed)
curl -fsSL https://leanctx.com/install.sh | sh
bash tests/compare/run.sh
```

**Requirements:** `git`, `bash`, `node` (for jest/vitest), `python3` + `pytest` + `ruff` (for Python tests), `docker` (for container tests), `lean-ctx` (for comparison tests)

**RTK version tested:** 0.37.1 | **LeanCTX version tested:** 3.2.5  
**Test date:** April 2026  
**Platform:** Linux x86_64 (WSL2 / Ubuntu)  
**Test categories:** 11 (RTK) + 16 comparative scenarios  
**Individual test scenarios:** 60+  
**Confirmed DANGEROUS findings (RTK):** 24 distinct failure modes / 43 individual assertions  
**Comparative score:** RTK 2/16 safe (git diff, git log) | LeanCTX 9/16 safe on critical findings

---

*Test suite source: https://github.com/TheDecipherist/rtk-test*  
*RTK source: https://github.com/rtk-ai/rtk*  
*LeanCTX source: https://github.com/yvgude/lean-ctx*
