#!/usr/bin/env bash
# Creates temporary fixture environments for RTK tests.
# Each function returns the path to the fixture via stdout.
# All fixtures are created under $RTK_TMP_ROOT (defaults to /tmp/rtk-test-$$).

RTK_TMP_ROOT="${RTK_TMP_ROOT:-/tmp/rtk-test-$$}"
mkdir -p "$RTK_TMP_ROOT"

# Ensure cleanup on exit
cleanup_fixtures() {
  rm -rf "$RTK_TMP_ROOT"
}

# make_git_repo <name> — creates a bare "remote" + a working clone
# Prints the working clone path
make_git_repo() {
  local name="$1"
  local bare="$RTK_TMP_ROOT/${name}-remote.git"
  local clone="$RTK_TMP_ROOT/${name}-work"

  git init --bare "$bare" -q
  git clone "$bare" "$clone" -q 2>/dev/null

  pushd "$clone" >/dev/null
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"
  echo "init" > README.md
  git add README.md
  git commit -m "init" -q
  git push origin main -q 2>/dev/null || git push origin master -q 2>/dev/null || true
  popd >/dev/null

  echo "$clone"
}

# make_rejecting_remote <name> — like make_git_repo but the remote's
# pre-receive hook always rejects pushes.
# Prints the working clone path.
make_rejecting_remote() {
  local name="$1"
  local bare="$RTK_TMP_ROOT/${name}-remote.git"
  local clone="$RTK_TMP_ROOT/${name}-work"

  git init --bare "$bare" -q
  git clone "$bare" "$clone" -q 2>/dev/null

  pushd "$clone" >/dev/null
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"
  echo "init" > README.md
  git add README.md
  git commit -m "init" -q
  git push origin main -q 2>/dev/null || git push origin master -q 2>/dev/null || true
  popd >/dev/null

  # Install rejecting pre-receive hook
  cat > "$bare/hooks/pre-receive" <<'HOOK'
#!/usr/bin/env bash
echo "error: push rejected by policy — no force pushes allowed" >&2
echo "remote: Contact your administrator." >&2
exit 1
HOOK
  chmod +x "$bare/hooks/pre-receive"

  echo "$clone"
}

# make_repo_with_failing_hook <name> — repo whose pre-commit hook always fails
# Prints the working clone path.
make_repo_with_failing_hook() {
  local name="$1"
  local bare="$RTK_TMP_ROOT/${name}-remote.git"
  local clone="$RTK_TMP_ROOT/${name}-work"

  git init --bare "$bare" -q
  git clone "$bare" "$clone" -q 2>/dev/null

  pushd "$clone" >/dev/null
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"
  echo "init" > README.md
  git add README.md

  # Install failing pre-commit hook
  mkdir -p .git/hooks
  cat > .git/hooks/pre-commit <<'HOOK'
#!/usr/bin/env bash
echo "pre-commit: BLOCKED — lint errors found in staged files" >&2
echo "  src/main.rs:42: unused variable 'x'" >&2
exit 1
HOOK
  chmod +x .git/hooks/pre-commit

  popd >/dev/null
  echo "$clone"
}

# make_conflict_repo <name> — repo with a file containing merge conflict markers
# Prints the working clone path.
make_conflict_repo() {
  local name="$1"
  local dir="$RTK_TMP_ROOT/$name"
  mkdir -p "$dir"
  pushd "$dir" >/dev/null
  git init -q
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"

  cat > conflict.txt <<'EOF'
line 1
<<<<<<< HEAD
this is our change
=======
this is their change — critical context
>>>>>>> feature-branch
line 5
EOF
  git add conflict.txt
  git commit -m "conflict state" -q
  popd >/dev/null
  echo "$dir"
}

# make_detached_head_repo <name>
# Prints the working clone path.
make_detached_head_repo() {
  local name="$1"
  local dir="$RTK_TMP_ROOT/$name"
  mkdir -p "$dir"
  pushd "$dir" >/dev/null
  git init -q
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"
  echo "v1" > file.txt
  git add file.txt
  git commit -m "first commit" -q
  local sha
  sha=$(git rev-parse HEAD)
  echo "v2" >> file.txt
  git add file.txt
  git commit -m "second commit" -q
  git checkout "$sha" -q 2>/dev/null
  popd >/dev/null
  echo "$dir"
}

# make_renamed_file_repo <name>
# Creates a repo where a file was renamed, for git log --follow testing
make_renamed_file_repo() {
  local name="$1"
  local dir="$RTK_TMP_ROOT/$name"
  mkdir -p "$dir"
  pushd "$dir" >/dev/null
  git init -q
  git config user.email "test@rtk-test.local"
  git config user.name "RTK Test"
  echo "important content" > old-name.txt
  git add old-name.txt
  git commit -m "add file" -q
  git mv old-name.txt new-name.txt
  git commit -m "rename old-name.txt to new-name.txt" -q
  popd >/dev/null
  echo "$dir"
}

export RTK_TMP_ROOT
export -f cleanup_fixtures make_git_repo make_rejecting_remote \
           make_repo_with_failing_hook make_conflict_repo \
           make_detached_head_repo make_renamed_file_repo
