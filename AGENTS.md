# Working in this repository

This is the Ansible role `lwojcik.github_action_runner`. It supports Debian 13 (trixie) and ansible-core 2.21 or newer. [README.md](README.md) describes how to use it.

Variable names and the files installed on servers are the public interface. Treat renaming or removing any of them as a breaking change.

The role depends on no other role or collection. `templates/report.sh.j2` is the same file in `lwojcik.github_action_runner` and `lwojcik.github_workflow_dispatch`; change both together.

## Checks

```sh
pip install -r requirements-test.txt
```

| Command | Checks | Needs |
|---|---|---|
| `ansible-lint` | Ansible and YAML | |
| `shellcheck --shell=sh .githooks/commit-msg tests/*.sh molecule/default/files/*` | Shell scripts | |
| `tests/run.sh` | Renders every template, lints the rendered scripts, runs the check and cleanup scripts against stubbed `systemctl`, `docker`, `curl` and `alert` | `ansible-playbook`, `shellcheck` |
| `tests/molecule.sh` | The role converges on Debian 13 with systemd, is idempotent, registers, unregisters and removes runners, mails about a stopped one, and refuses public repos and bad names | Docker with privileged containers, `rsync` |

The tests never contact GitHub: `gh` is a stub and the runner release is a fake tarball. They test the role, not the runner. Docker mode is covered only by `tests/run.sh`; try it on a real server.

## Conventions and releases

Conventional Commits (`git config core.hooksPath .githooks`), tests in CircleCI, releases through the Release workflow, which uses [lwojcik/github-action-ansible-galaxy-release](https://github.com/lwojcik/github-action-ansible-galaxy-release) and has a dry run option. The version is the git tag; do not tag or edit `CHANGELOG.md` by hand. The workflow needs the secrets `GALAXY_API_KEY` and `RELEASE_TOKEN`.
