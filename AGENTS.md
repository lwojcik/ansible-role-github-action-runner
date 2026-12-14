# Working in this repository

This is the Ansible role `lwojcik.github_action_runner`. It supports Debian 13 (trixie) and ansible-core 2.21 or newer. [README.md](README.md) describes how to use it.

Variable names and the files installed on servers are the public interface. Treat renaming or removing any of them as a breaking change.

The role depends on no other role or collection. `templates/report.sh.j2` is the same file in `lwojcik.github_action_runner` and `lwojcik.github_workflow_dispatch`; change both together.

## Checks

```sh
pip install -r requirements-test.txt
```

| Command | Checks |
|---|---|
| `ansible-lint` | Ansible and YAML |
| `shellcheck --shell=sh .githooks/commit-msg` | Shell scripts |

The role registers with GitHub, so it has no automated test. Try changes on a real server.

## Conventions and releases

Conventional Commits (`git config core.hooksPath .githooks`), tests in CircleCI, releases through the Release workflow, which uses [lwojcik/github-action-ansible-galaxy-release](https://github.com/lwojcik/github-action-ansible-galaxy-release) and has a dry run option. The version is the git tag; do not tag or edit `CHANGELOG.md` by hand. The workflow needs the secrets `GALAXY_API_KEY` and `RELEASE_TOKEN`.
