#!/bin/sh
# Tests that need no server and no GitHub access: renders the templates, lints the rendered
# scripts and runs the check and cleanup scripts against stubbed systemctl, docker, curl and
# logger commands. Usage: tests/run.sh   (needs ansible-playbook, shellcheck and python3 with
# PyYAML on PATH; `pip install -r requirements-test.txt` provides them)
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failures=0

fail() { echo "FAIL: $*" >&2; failures=$((failures + 1)); }
ok() { echo "ok: $*"; }

# expect_calls <name>: the alert calls recorded so far must equal stdin.
expect_calls() {
    cat > "$work/expected"
    if diff -u "$work/expected" "$work/alert.log" > "$work/diff"; then ok "$1"; else fail "$1"; cat "$work/diff" >&2; fi
}

# --- Render -------------------------------------------------------------------------------------
mkdir "$work/runners" "$work/bin"
ANSIBLE_NOCOLOR=1 ANSIBLE_LOCALHOST_WARNING=False ANSIBLE_INVENTORY_UNPARSED_WARNING=False \
    ansible-playbook -i localhost, "$root/tests/render.yml" \
    -e "out=$work/out" -e github_runner_name_prefix=testhost -e "github_runner_base_dir=$work/runners" > "$work/render.log" 2>&1 \
    || { cat "$work/render.log" >&2; echo "FAIL: the templates do not render" >&2; exit 1; }
ok "templates render"

# --- Static checks on the rendered files --------------------------------------------------------
for variant in plain token; do
    for f in runner-check runner-check-docker runner-cleanup runner-cleanup-docker runner-entrypoint.sh; do
        file="$work/out/$variant/$f"
        if sh -n "$file" 2> "$work/err" && shellcheck --shell=sh "$file" > "$work/err" 2>&1; then
            ok "$variant/$f passes sh -n and shellcheck"
        else
            fail "$variant/$f"; cat "$work/err" >&2
        fi
    done
done

if python3 -I - "$work/out/plain/compose.yaml" <<'PY'
import sys, yaml
doc = yaml.safe_load(open(sys.argv[1]))
assert set(doc["services"]) == {"owner-repo-name", "org-some-org"}, doc["services"]
assert set(doc["volumes"]) == {"owner-repo-name", "org-some-org"}, doc["volumes"]
for svc in doc["services"].values():
    assert svc["read_only"] and svc["cap_drop"] == ["ALL"], svc
PY
then ok "compose.yaml is valid and hardened"; else fail "compose.yaml"; fi

if grep -rq 'ghp_test' "$work/out"; then
    fail "the status token leaked into a rendered file"
else
    ok "the status token is never written into a script"
fi

# --- Stubs --------------------------------------------------------------------------------------
# Each stub reads its behaviour from files in $STUB_DIR, so a test only has to write them.
cat > "$work/bin/logger" <<'STUB'
#!/bin/sh
# Like the real logger, reads stdin only when it is given no message: the scripts call it as
# `logger -t <tag> -p <priority>` with a pipe, or with the message as a fifth argument.
[ $# -gt 4 ] || cat > /dev/null
STUB
cat > "$work/bin/systemctl" <<'STUB'
#!/bin/sh
# systemctl is-active --quiet github-runner-<slug>.service ; systemctl status ...
if [ "$1" = is-active ]; then
    unit=$(basename "$3" .service)
    grep -qx "${unit#github-runner-}" "$STUB_DIR/active"
    exit $?
fi
eval "unit=\${$#}"
echo "stub status of $unit"
exit 3
STUB
cat > "$work/bin/pgrep" <<'STUB'
#!/bin/sh
# pgrep -u <user> -f Runner.Worker: succeeds (busy) when the user is listed in $STUB_DIR/busy
grep -qx "$2" "$STUB_DIR/busy"
STUB
cat > "$work/bin/docker" <<'STUB'
#!/bin/sh
case $1 in
    info) [ ! -f "$STUB_DIR/docker_down" ] ;;
    volume) cat "$STUB_DIR/volumes" ;;
    inspect)
        eval "name=\${$#}"
        state=$(grep "^${name#github-runner-} " "$STUB_DIR/containers" | cut -d' ' -f2)
        [ -n "$state" ] && echo "$state"
        ;;
    logs) echo "stub container log" ;;
esac
STUB
cat > "$work/bin/curl" <<'STUB'
#!/bin/sh
# Writes $STUB_DIR/github_body to the --output file and prints the HTTP code (default 200).
out=
while [ $# -gt 0 ]; do
    [ "$1" = --output ] && out=$2
    shift
done
cat "$STUB_DIR/github_body" > "$out"
cat "$STUB_DIR/github_code" 2> /dev/null || printf 200
STUB
cat > "$work/bin/alert" <<'STUB'
#!/bin/sh
# Records the arguments and, for --key, the first line of the details on stdin.
if [ "$1" = --key ]; then echo "$* | $(head -n 1)" >> "$STUB_DIR/alert.log"; else echo "$*" >> "$STUB_DIR/alert.log"; fi
STUB
chmod +x "$work"/bin/*
STUB_DIR=$work
ALERT_COMMAND=$work/bin/alert
PATH=$work/bin:$PATH
export STUB_DIR ALERT_COMMAND PATH

reset_stubs() {
    : > "$work/alert.log"; : > "$work/active"; : > "$work/busy"; : > "$work/volumes"; : > "$work/containers"
    rm -f "$work/docker_down" "$work/github_code"
}
msg_up='The runner process on this server is up, but GitHub lists runner testhost-owner-repo-name as'
msg_fix='so it takes no jobs. Check its logs and re-run the github_runner playbook if the registration is gone.'

# --- runner-check (host) ------------------------------------------------------------------------
reset_stubs
mkdir "$work/runners/up" "$work/runners/down"
echo up > "$work/active"
sh "$work/out/plain/runner-check"
expect_calls "host check: --clear for a running runner, --key for a stopped one" <<END
--key runner-down GitHub runner down is down | stub status of github-runner-down.service
--clear runner-up
END

# --- runner-check (host) with the GitHub status check -------------------------------------------
reset_stubs
echo up > "$work/active"
echo '{"runners":[]}' > "$work/github_body"
rmdir "$work/runners/down"
sh "$work/out/token/runner-check"
expect_calls "host check: a runner with no known GitHub scope is a warning, not an outage" <<END
--clear runner-up
--key runner-github-api Can't check the GitHub runner status | No GitHub scope is known for up.
END

rmdir "$work/runners/up"
mkdir "$work/runners/owner-repo-name"

reset_stubs
echo owner-repo-name > "$work/active"
echo '{"runners":[{"name":"testhost-owner-repo-name","status":"offline"}]}' > "$work/github_body"
sh "$work/out/token/runner-check"
expect_calls "host check: a runner GitHub lists as offline is reported" <<END
--clear runner-owner-repo-name
--clear runner-github-api
--key runner-owner-repo-name-github GitHub shows runner owner-repo-name as offline | $msg_up offline, $msg_fix
END

reset_stubs
echo owner-repo-name > "$work/active"
echo '{"runners":[]}' > "$work/github_body"
sh "$work/out/token/runner-check"
expect_calls "host check: a runner missing from GitHub is reported" <<END
--clear runner-owner-repo-name
--clear runner-github-api
--key runner-owner-repo-name-github GitHub shows runner owner-repo-name as missing | $msg_up missing, $msg_fix
END

reset_stubs
echo owner-repo-name > "$work/active"
echo '{"runners":[{"name":"testhost-owner-repo-name","status":"online"}]}' > "$work/github_body"
sh "$work/out/token/runner-check"
expect_calls "host check: an online runner clears its alerts" <<END
--clear runner-owner-repo-name
--clear runner-github-api
--clear runner-owner-repo-name-github
END

reset_stubs
echo owner-repo-name > "$work/active"
echo 'bad credentials' > "$work/github_body"
printf 401 > "$work/github_code"
sh "$work/out/token/runner-check"
expect_calls "host check: an API error is a warning, not an outage" <<END
--clear runner-owner-repo-name
--key runner-github-api Can't check the GitHub runner status | GitHub answered HTTP 401 for repos/Owner/Repo.Name/actions/runners: bad credentials
END

# --- runner-check-docker ------------------------------------------------------------------------
reset_stubs
touch "$work/docker_down"
printf 'ghr-alpha\n' > "$work/volumes"
sh "$work/out/plain/runner-check-docker"
expect_calls "docker check: a stopped daemon is one alert, not one per runner" <<END
--key runner-docker Docker is down, GitHub runners can't be checked | The Docker daemon is not answering, so the GitHub runner containers can't be checked.
END

reset_stubs
printf 'ghr-alpha\nghr-beta\nghr-gamma\n' > "$work/volumes"
printf 'alpha running\nbeta exited\n' > "$work/containers"
sh "$work/out/plain/runner-check-docker"
expect_calls "docker check: running, stopped and missing containers" <<END
--clear runner-docker
--clear runner-alpha
--key runner-beta GitHub runner beta is down | Container github-runner-beta is exited.
--key runner-gamma GitHub runner gamma is down | Container github-runner-gamma is missing.
END

# --- runner-cleanup (host) ----------------------------------------------------------------------
rm -rf "$work/runners"
mkdir "$work/runners"
for s in idle busy; do
    d=$work/runners/$s
    mkdir -p "$d/_work/_tool" "$d/_work/old" "$d/_work/new" "$d/_diag"
    touch "$d/_diag/new.log" "$d/_diag/old.log"
    touch -t 200001010000 "$d/_work/old" "$d/_work/_tool" "$d/_diag/old.log"
done
reset_stubs
echo ghr-busy > "$work/busy"
sh "$work/out/plain/runner-cleanup"
r=$work/runners
if [ ! -e "$r/idle/_work/old" ] && [ -d "$r/idle/_work/new" ] && [ -d "$r/idle/_work/_tool" ] \
    && [ ! -e "$r/idle/_diag/old.log" ] && [ -e "$r/idle/_diag/new.log" ]; then
    ok "cleanup: removes old work and logs, keeps recent files and _tool"
else
    fail "cleanup of an idle runner"
fi
if [ -d "$r/busy/_work/old" ] && [ -e "$r/busy/_diag/old.log" ]; then
    ok "cleanup: leaves a runner with a job running alone"
else
    fail "cleanup touched a busy runner"
fi

# --- Result -------------------------------------------------------------------------------------
if [ "$failures" -gt 0 ]; then echo "$failures check(s) failed." >&2; exit 1; fi
echo "All checks passed."
