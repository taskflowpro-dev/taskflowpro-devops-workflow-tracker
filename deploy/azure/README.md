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

Future Jenkins automation should build the same-origin frontend, publish approved
commit tags, verify the deployment host key, and update image references without
rotating credentials. Validate the mount before starting and verify health,
database persistence, and public TLS before enabling a public rollout.
