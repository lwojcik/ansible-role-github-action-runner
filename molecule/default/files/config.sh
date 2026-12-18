#!/bin/sh
# Stands in for the runner's config.sh: records what it was called with and the token it got.
cd "$(dirname "$0")" || exit 1
if [ "$1" = remove ]; then
    echo "remove $(basename "$PWD") token=$ACTIONS_RUNNER_INPUT_TOKEN" >> /var/tmp/fake-runner.log
    rm -f .runner
    exit 0
fi
echo "register $* token=$ACTIONS_RUNNER_INPUT_TOKEN user=$(id -un)" >> /var/tmp/fake-runner.log
url=
while [ $# -gt 0 ]; do
    [ "$1" = --url ] && url=$2
    shift
done
printf '{ "gitHubUrl": "%s" }\n' "$url" > .runner
