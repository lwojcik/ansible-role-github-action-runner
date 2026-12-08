# lwojcik.github_action_runner

[![CircleCI](https://dl.circleci.com/status-badge/img/circleci/V1dwBRtheV4cbV1fcyMadH/SBigsgXLEku4SUEvFm6QFk/tree/main.svg?style=shield)](https://dl.circleci.com/status-badge/redirect/circleci/V1dwBRtheV4cbV1fcyMadH/SBigsgXLEku4SUEvFm6QFk/tree/main)

Sets up self-hosted GitHub Actions runners on Debian, one per private repo or org.

- The runner release is pinned and checksum-verified, with auto-update off.
- Public repos are refused, and an org runner needs a runner group limited to selected private repos.
- `host` mode: one unprivileged user and sandboxed systemd service per runner.
- `docker` mode (needs Docker installed): one container per runner, with no Docker socket, no capabilities and a read-only root filesystem. Jobs cannot run docker commands, sudo or apt.
- Runners of repos you take off the list are unregistered and removed.
- A timer reports runners that are down; with a read-only token, also runners GitHub shows offline.

Supported and tested: Debian 13 (trixie), ansible-core 2.21 or newer.

## Requirements

The GitHub CLI (`gh`) on the machine that runs the playbook, with admin access to the repos and orgs: either logged in, or with a token in `GH_TOKEN` for CI and AWX. Registration tokens are fetched there and never stored on the server.

## Install

In `requirements.yml`:

```yaml
roles:
  - name: lwojcik.github_action_runner
    version: v0.1.0
```

Then `ansible-galaxy install -r requirements.yml`.

## Use

```yaml
- name: Set up GitHub Actions runners
  hosts: build_servers
  become: true
  roles:
    - role: lwojcik.github_action_runner
      vars:
        github_runner_repos: [my-org/my-app]
```

## Main variables

All variables are listed in [defaults/main.yml](defaults/main.yml).

| Variable                     | Default              | Meaning                                        |
| ---------------------------- | -------------------- | ---------------------------------------------- |
| `github_runner_repos`        | unset                | Private repos (`owner/repo`) that get a runner |
| `github_runner_orgs`         | unset                | Orgs that get an org-wide runner               |
| `github_runner_org_group`    | `""`                 | Runner group, required for orgs                |
| `github_runner_mode`         | `host`               | `host` or `docker`                             |
| `github_runner_name_prefix`  | `inventory_hostname` | Runner names in GitHub are `<prefix>-<slug>`   |
| `github_runner_labels`       | `[]`                 | Extra labels                                   |
| `github_runner_status_token` | unset                | Read-only token for the online check           |

## Alerts

A timer checks that the runners are up and logs problems to the journal. To be told about them, install a command at `/usr/local/sbin/alert`. It is called as `alert --key <key> <subject>` with details on stdin, and `alert --clear <key>` once fixed.

## File integrity checks

In `host` mode, runners constantly write to `_work`, `_diag`, `.cache`, `.local`, `.dotnet`, `.nuget` and `.npm` under `/opt/github-runner/<runner>`. Exclude those if you use a tool such as [AIDE](https://github.com/lwojcik/ansible-role-debian-aide).

To start workflows on time, see [lwojcik.github_workflow_dispatch](https://github.com/lwojcik/ansible-role-github-workflow-dispatch).

## License

MIT
