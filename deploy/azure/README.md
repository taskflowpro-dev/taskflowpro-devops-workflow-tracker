# Azure demo deployment

Run this stack on the existing Ubuntu VM. Start and deallocate it with
`az vm start -g taskflow-azure-rg -n taskflow-azure-vm` and
`az vm deallocate -g taskflow-azure-rg -n taskflow-azure-vm`.

## Prepare the disk and runtime

Verify Azure shows the 32 GiB PostgreSQL disk at LUN 0, then run
`sudo sh prepare-disk.sh`. The script checks the Azure device link, size,
disk type, OS device, mount state and filesystem signatures before formatting
an unused disk. It mounts the filesystem by UUID at `/srv/taskflow-data`,
records that UUID for the service check, and creates a private PostgreSQL
directory. The official PostgreSQL entrypoint sets the database directory
owner at initialization.

Install `compose.yaml` and `nginx.conf` under `/opt/taskflow-azure`, and copy
`taskflow-azure.service` to `/etc/systemd/system/`. In the deployment directory,
create a root-owned `.env` with mode 0600. Set `API_IMAGE` and `WEB_IMAGE`
to approved commit-tagged images and set stable, separate `DATABASE_PASSWORD`
and `JWT_SECRET` values. Use a high-entropy JWT secret of at least 32 characters.
Keep the same database password across restarts and back up the database separately.

Build the frontend with `NEXT_PUBLIC_API_URL=` (an explicitly empty build
argument), so the browser calls the same origin. Build off the VM, then pull
approved tags from Docker Hub or transfer locally built images through verified
SSH. Run `sudo systemctl daemon-reload`, then enable the stack with
`sudo systemctl enable --now taskflow-azure`.
The service requires the mount and checks its UUID before starting Compose.
Docker restart policies are deliberately omitted so the Docker daemon cannot
start PostgreSQL independently of that check after reboot.

## Demo access and verification

After starting the VM, forward the loopback proxy with
`ssh -i ~/.ssh/taskflow-azure-ed25519 -N -L 8000:127.0.0.1:8000 taskflowadmin@<vm-ip>`
and open `http://localhost:8000`. Use the dedicated key from an approved SSH
source and verify the server host key. The tunnel encrypts
traffic to the VM. Trusted public HTTPS needs a separate configuration before
public use. The proxy routes `/api/` to Spring Boot. PostgreSQL and the internal
API and frontend ports have no host bindings.

Limits are 1 GiB for the API (512 MiB JVM heap), 768 MiB for PostgreSQL,
512 MiB for Next.js, and 128 MiB for Nginx. Check container health with
`sudo docker compose ps` in the deployment directory, memory and CPU with
`sudo docker stats --no-stream`, and disk placement with
`findmnt --mountpoint /srv/taskflow-data`. If the mount check fails, inspect
the Azure disk attachment, UUID and fstab before restoring service. Review
service logs locally and redact credentials before sharing diagnostics.

## Phase E verification and open checks

- Public HTTPS is pending. Demo access uses the SSH tunnel to the loopback proxy.
- The dedicated SSH key and tunnel worked during initial testing. Direct SSH
  timed out intermittently during follow-up checks. Azure Run Command was used
  for guest verification while preserving the SSH access rule.
- A controlled VM restart verified automatic stack startup and PostgreSQL data
  persistence. A separate container-only restart test remains unverified.
- The local Docker stack was healthy earlier in the phase. Docker Desktop's
  engine was unreachable during the final check, so its final health is unverified.

## Jenkins pipeline

The main Jenkinsfile checks out the source, checks Docker, and formats and
validates both Terraform configurations with backend initialization disabled.
It runs the Maven tests against a disposable PostgreSQL instance with no
published port, and runs Vitest in a disposable Node container. It then builds
and publishes the existing short-SHA images on non-PR builds. The local frontend
keeps its localhost API setting. Only an exact non-PR checkout of
`origin/main` can publish `latest` or mirror the official PostgreSQL 16 image
to the team's `taskflow-postgres:16` repository tag. The Azure stack keeps its
configured PostgreSQL image and persistent disk.
`Jenkinsfile.local-build` remains the local Compose deployment entry point.

The exact `origin/feature/terraform-integration` tip also builds a frontend with
an empty `NEXT_PUBLIC_API_URL` and publishes both Azure images with
`azure-<full-commit-sha>` tags. Jenkins captures the digests returned by Docker
Hub and sends the approved commit and both digests to the VM. The VM pulls
those exact digests. The Azure stage never publishes `latest`.

Keep the separate `Jenkinsfile.deploy` job disabled for this Azure VM. The file
is preserved for review with its owner. Its direct Compose restart skips the
reviewed-commit approval and persistent-disk checks. If a separate deployment
job is needed, have it use the same pinned SSH host key, approval checks and
restricted release helper before enabling it for this VM.

| Jenkins setting | Requirement |
| --- | --- |
| `taskflow-dockerhub-credentials` | Existing username/token credential with push access to both application repositories and the PostgreSQL mirror. |
| `taskflow-azure-deploy-ssh` | Dedicated SSH username and private key for the restricted VM deployment account. Use a non-interactive key dedicated to this job. |
| `taskflow-azure-known-hosts` | Jenkins secret file containing the VM's trusted OpenSSH host key entry for the exact configured hostname/IP. Verify it through an authenticated VM console or Azure Run Command before adding it. |
| `TASKFLOW_AZURE_HOST` | Approved VM hostname or IPv4 address configured by the job administrator. |
| `taskflow-azure-approvers` | Jenkins users or identity-provider group allowed to approve via the input step. Jenkins administrators can also approve. |

Run credentialed builds in a restricted Jenkins folder or job that checks out
reviewed, trusted source. Scope deployment credentials to that job's folder,
restrict job configuration and Replay permissions, and keep untrusted PR jobs
on separately scoped agents without access to deployment or registry
credentials. The Jenkinsfile stage conditions supplement those permissions.

The Linux amd64 rootless Docker agent needs Git, Bash, Terraform, Docker, OpenSSH, and
outbound HTTPS to dependency, provider, and Docker Hub registries. From the
actual agent, confirm its stable public egress IPv4 with the network
administrator or an approved lookup. The existing administrator CIDR only
works for Jenkins if the agent shares that egress. If different, approve the
agent's stable `/32` separately before changing any SSH rules. TCP 22 must be
reachable from that address. Keep the existing SSH restrictions until this is
confirmed.

## Enable and run an approved deployment

1. Start the VM manually using the command above. Check the disk, current
   stack, and existing image references as the VM administrator. The two
   `.env` image assignments must each be a single unquoted line with a tagged
   reference from the configured Docker Hub repositories. If the existing
   Phase E images were transferred locally, retain them in the root Docker
   cache under their verified repository tags for rollback. Keep `.env`
   root-owned and mode 0600. Private image repositories require separately
   managed read-only Docker Hub access for root on the VM.
2. Install the reviewed helper and keep the deployment directory, systemd
   unit and configuration root-owned and unwritable by the Jenkins user.
   From the checked-out deployment directory, run
   `sudo install -m 0755 -o root -g root taskflow-azure-release.sh /usr/local/sbin/taskflow-azure-release`.
   Create a dedicated deployment account outside the Docker and sudo admin
   groups. Allow only the exact helper with no arguments through a sudoers
   rule edited with `visudo`. Replace the account name if needed.

   ~~~sudoers
   taskflowdeploy ALL=(root) NOPASSWD: /usr/local/sbin/taskflow-azure-release ""
   ~~~

   In the account's authorized keys, restrict the dedicated Jenkins public key
   to the forced command. The account and authorized keys must be managed by
   the VM administrator.

   ~~~text
   restrict,command="/usr/bin/sudo -n /usr/local/sbin/taskflow-azure-release" <dedicated-Jenkins-public-key>
   ~~~
3. Run the trusted Jenkins job manually with `DEPLOY_AZURE=true` and
   `AZURE_REVIEWED_SHA` set to the exact reviewed 40-character Git SHA. The
   default run performs CI without connecting to Azure. PRs, tags, other
   branches, stale checkouts and SHA mismatches cannot reach deployment.
   Confirm the displayed commit at the approval prompt. Jenkins connects
   using the pinned host key only after approval.
4. The VM helper locks releases, checks the disk UUID, validates Compose
   without printing environment values, and pulls only the two application
   images. It records the previous image pair and atomically updates the
   two image lines, preserving database and JWT settings. It restarts the
   existing systemd service, then checks all four container health checks,
   the requested image references, and HTTP through the loopback proxy.
5. Verify the demo over the administrator SSH tunnel, exercise database-backed
   flows and confirm data persistence. Deallocate the VM when testing ends.
   Future VM startup automation could use a distinct Azure identity limited
   to starting and reading this VM, after a separate approval.

## Recovery

If Jenkins cannot connect, check the VM power state, the agent's actual egress
IP, NSG restrictions, and the independently verified host key. If pulling fails,
check the registry digest and VM read permissions. If startup or health fails,
inspect `systemctl status taskflow-azure` and local container logs as the VM
administrator. Redact database credentials and tokens before sharing logs.

A failing release leaves the selected image references and the previous pair
on the VM for diagnosis. Before attempting another release, review Flyway
migrations, take a database backup if needed, and check whether the prior
application is compatible with the current schema. If compatible, an
administrator can run
`sudo /usr/local/sbin/taskflow-azure-release --rollback-schema-compatible`.
The helper applies the same mount and health checks. It pulls pinned previous
images by digest and uses the cached copy of any legacy tag. Application
rollback leaves the PostgreSQL data and schema in place. An incompatible
migration requires a separately reviewed database recovery procedure.
