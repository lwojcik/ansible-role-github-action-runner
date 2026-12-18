#!/bin/sh
# Runs the Molecule scenario against this checkout. Needs Docker.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
export ANSIBLE_COLLECTIONS_PATH="$root/.ansible/collections"

ansible-galaxy collection install -r "$root/molecule/requirements.yml" -p "$ANSIBLE_COLLECTIONS_PATH"

# The scenario names the role as people install it.
mkdir -p "$root/.ansible/roles"
ln -sfn "$root" "$root/.ansible/roles/lwojcik.github_action_runner"

# With JUNIT_OUTPUT_DIR set, write the "Assert ..." tasks as JUnit test results.
if [ -n "${JUNIT_OUTPUT_DIR:-}" ]; then
    mkdir -p "$JUNIT_OUTPUT_DIR"
    JUNIT_OUTPUT_DIR=$(cd "$JUNIT_OUTPUT_DIR" && pwd)
    export JUNIT_OUTPUT_DIR
    export ANSIBLE_CALLBACKS_ENABLED=ansible.builtin.junit
    export JUNIT_TEST_CASE_PREFIX=Assert
fi

cd "$root"
trap 'molecule destroy' EXIT
# With --destroy=never, "molecule test" would reuse a container left by an earlier run.
molecule destroy
molecule test --destroy=never
env -u ANSIBLE_CALLBACKS_ENABLED molecule side-effect
