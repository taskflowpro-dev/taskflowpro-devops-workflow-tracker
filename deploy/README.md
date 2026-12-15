# Deployment

Everything used to run TaskFlow Pro on the Azure VM.

```
deploy/
  ansible/       Release playbook, run by Jenkinsfile.deploy (job taskflow-cd)
  vm/            Files that live on the VM: compose.yaml, nginx.conf,
                 taskflow-azure.service, prepare-disk.sh
  deprecated/    Scripts no pipeline uses, kept for reference (see below)
```

## How a release works

1. `Jenkinsfile` (CI) builds both images on a push to `main`, pushes them to
   Docker Hub tagged with the commit SHA, and starts `taskflow-cd` with the SHA
   and the two image digests.
2. `Jenkinsfile.deploy` (CD) builds the Ansible runner image from
   `ansible/Dockerfile` and runs `ansible/release.yml` inside it. The Jenkins
   agent is a university machine with rootless Docker and no sudo, so nothing
   is installed on the agent itself.
3. The playbook connects to the VM over SSH with a password
   (`azure-vm-credentials`, also used for sudo) and the pinned ED25519 host key.
   It then:
   - checks `.env` is a root-owned regular file with mode 0600;
   - checks the data disk UUID and the PostgreSQL directory;
   - syncs `vm/compose.yaml`, `vm/nginx.conf` and `vm/taskflow-azure.service`
     to the VM, only when they differ (see "Changing VM configuration");
   - pulls the two images by digest;
   - validates the Compose configuration with the new image lines;
   - saves the previous image pair to `.previous-images`;
   - replaces only the `API_IMAGE` and `WEB_IMAGE` lines in `.env`;
   - restarts `taskflow-azure.service`;
   - waits for all four containers and `http://127.0.0.1:8000/login`.

Jenkins runs one release at a time (`disableConcurrentBuilds`).

Only `main` is built and deployed. A branch or pull request runs the checkout
stage only. How CI is started (polling schedule or a manual run) is set in the
Jenkins job; see "Started by" at the top of a build to find out which.

To confirm a release, check that the commit SHA appears as a tag on both Docker
Hub repositories (`hirukshanan/taskflow-backend` and
`hirukshanan/taskflow-frontend`), and that the VM runs it:
`sudo grep -E '^(API_IMAGE|WEB_IMAGE)=' /opt/taskflow-azure/.env` and
`sudo docker ps`.

## Jenkins requirements

| Item | Requirement |
| --- | --- |
| Agent label | `rootless-docker`, with `DOCKER_HOST=unix:///run/user/1001/docker.sock` |
| On the agent | Docker and `ssh-keygen` only |
| `taskflow-dockerhub-credentials` | Docker Hub user and token with push access to both repositories |
| `azure-vm-credentials` | Username and password of the VM deployment account (needs sudo) |
| `taskflow-azure-known-hosts` | Secret file with the VM's host key entry |
| Network | The agent's egress IP must be allowed to reach the VM on TCP 22 |

## On the VM

The VM was first set up by hand. The deployment directory is
`/opt/taskflow-azure` (root-only, mode 0750) and holds
`compose.yaml` and `nginx.conf` (kept in sync from `vm/` on each release) and a
root-owned `.env` (mode 0600) with `API_IMAGE`, `WEB_IMAGE`, `DATABASE_PASSWORD`
and `JWT_SECRET`, which stays on the VM. The playbook's `deploy_dir` variable
(`ansible/release.yml`) must match the real deployment directory.

`vm/prepare-disk.sh` is the one-time script that formats and mounts the 32 GiB
PostgreSQL disk at `/srv/taskflow-data` and records its UUID in
`/etc/taskflow-azure-disk-uuid`. The service refuses to start if that UUID does
not match. Docker restart policies are omitted on purpose, so Docker cannot
start PostgreSQL before that check after a reboot.

Start and deallocate the VM with
`az vm start -g taskflow-azure-rg -n taskflow-azure-vm` and
`az vm deallocate -g taskflow-azure-rg -n taskflow-azure-vm`.

## Changing VM configuration

Edit the files in `vm/` and push to `main`. Each release copies
`compose.yaml` and `nginx.conf` into the deployment directory and the service
file into `/etc/systemd/system/` (running `daemon-reload` if it changed). The
`WorkingDirectory` line in the unit is set to the playbook's `deploy_dir`. A
changed file is replaced and the previous copy is kept beside it with a
timestamp. `compose.yaml` is checked with `docker compose config` before it is
written, and the service restart that follows every release applies the change.
`.env` is never copied, so secrets stay on the VM only. The first release after
this was added overwrites any difference between the VM files and `vm/`.

## Access

The site is public at `https://taskflowpro.eastasia.cloudapp.azure.com`. TLS
is handled by Caddy, which runs on the VM itself (not in Compose), listens on
ports 80 and 443, gets its certificate automatically and forwards to the nginx
proxy. Its config is `/etc/caddy/Caddyfile`:

```
taskflowpro.eastasia.cloudapp.azure.com {
	reverse_proxy 127.0.0.1:8000
}
```

Only that proxy is reachable from the host: the nginx container publishes
`127.0.0.1:8000` and nothing else. Do not publish port 80 or 443 from Compose,
because Caddy already holds them. nginx routes `/api/` to Spring Boot, returns
404 for `/actuator/`, and sends everything else to Next.js. PostgreSQL, the API
and the frontend have no host ports. The API's allowed origin
(`FRONTEND_ORIGIN` in `vm/compose.yaml`) is the HTTPS domain above, so change it
there if the domain changes. The NSG allows TCP 80 and 443 from the Internet
(`AllowWebProxy` in `terraform-azure/main.tf`).

An SSH tunnel to the proxy still works for private access:

```
ssh -i ~/.ssh/taskflow-azure-ed25519 -N -L 8000:127.0.0.1:8000 taskflowadmin@<vm-ip>
```

Memory limits: API 1 GiB (512 MiB JVM heap), PostgreSQL 768 MiB, Next.js
512 MiB, Nginx 128 MiB. Useful checks on the VM: `sudo docker compose ps` in the
deployment directory, `sudo docker stats --no-stream` and
`findmnt --mountpoint /srv/taskflow-data`.

## Recovery and rollback

If Jenkins cannot connect, check the VM power state, the agent's egress IP, the
NSG rules and the pinned host key. If the pull fails, check the digest and the
VM's Docker Hub access. If startup or health fails, run
`systemctl status taskflow-azure` and read the container logs on the VM, and
redact credentials before sharing them.

A failed release leaves the new and the previous image references on the VM.
Before another release, review Flyway migrations, back up the database if
needed, and check that the previous application works with the current schema.
To roll back, run `taskflow-cd` again with the commit SHA and image digests of
the earlier release. Rollback leaves the database data and schema untouched. An
incompatible migration needs a separately reviewed database recovery.

## Deprecated

`deprecated/` holds scripts that no pipeline calls. Do not delete them.

- `send-release.sh` and `taskflow-azure-release.sh`: the earlier deploy method.
  Jenkins ran the first over SSH, and it ran the second on the VM as a root
  helper installed at `/usr/local/sbin/taskflow-azure-release`, with a sudoers
  rule and a forced-command key. This is the fallback if the Ansible deploy
  cannot be used.
- `publish-images.sh`, `check-release-branch.sh`, `test-application.sh`:
  older CI helpers replaced by stages in `Jenkinsfile`.
