# Terraform validation

On Windows with Docker Desktop, use the default local backend and Docker
socket (`npipe:////./pipe/docker_engine`). Keep local variable values in the
ignored `terraform.tfvars` file. Windows continues to use
`terraform/terraform.tfstate`. Keep that state and its backups on Windows.

Install Terraform 1.5 or later on the Linux node labeled `rootless-docker`.
Run `uname -m` on that node to select the Linux package for its architecture,
then follow the [HashiCorp installation instructions](https://developer.hashicorp.com/terraform/install).
With the agent's service account and PATH, check `command -v terraform` and
`terraform version`. If the agent runs in a container, install Terraform in
the agent image and restart the agent with that image.

After verifying Docker, Jenkins exports `TF_VAR_docker_host` from
`DOCKER_HOST` (`unix:///run/user/1001/docker.sock`) for the validation stage.
From this directory the stage runs:

```sh
terraform version
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
```

Validation uses the checked-in Docker provider lock file and needs no database
or JWT credentials. Keep the platform hashes current when changing the provider
version or agent architecture.

Both images are built and pushed with the short commit SHA. Jenkins also tags
and pushes `latest` when the checkout reports `origin/main`, HEAD matches its
local remote-tracking ref, and the job has no pull request or tag metadata.
When `BRANCH_NAME` is present it must also be `main`. Feature, pull request,
tag, and ambiguous checkouts publish commit tags only. A main job using a
custom refspec must fetch `refs/heads/main` into `refs/remotes/origin/main`
to qualify.

## Prepare the Jenkins deployment host

Reserve one stable Linux node for deployment. Its dedicated service account must
own the rootless Docker daemon served at `unix:///run/user/1001/docker.sock`.
Use a host-specific Jenkins label in addition to `rootless-docker` when enabling
deployment. Check `id -u`, `command -v terraform flock`, and
`docker --host unix:///run/user/1001/docker.sock info` as the agent account.
Keep untrusted jobs off that account and daemon. If the agent is containerized,
mount the socket and persistent directory at the same paths inside the agent
and keep the UID stable across restarts.

On the host, replace `DEPLOY_USER` with the verified agent account and create
the directory on persistent storage outside every Jenkins workspace:

```sh
DEPLOY_USER=your-deployment-account
DEPLOY_GROUP=$(id -gn "$DEPLOY_USER")
sudo install -d -m 0700 -o "$DEPLOY_USER" -g "$DEPLOY_GROUP" \
  /var/lib/taskflow-terraform /var/lib/taskflow-terraform/backups
```

The [local backend](https://developer.hashicorp.com/terraform/language/backend/local)
in `jenkins.local.tfbackend` stores Jenkins state there. Before any future
deployment, use a dedicated checkout of the Terraform files, set `umask 077`,
and verify that the directory is writable, owned by the current account,
and mode `0700`. Require the expected node and UID before running this
guarded initialization from the `terraform/` directory. Run it under the
deployment lock described below. The explicit path argument makes the state
location mandatory even if the backend file omits the path.

```sh
set -eu
umask 077
state_dir=/var/lib/taskflow-terraform
test -d "$state_dir" && test -O "$state_dir" && test -w "$state_dir" || exit 1
test "$(stat -c '%a' "$state_dir")" = 700 || exit 1
test "$DOCKER_HOST" = unix:///run/user/1001/docker.sock || exit 1
test -S /run/user/1001/docker.sock || exit 1
test -r jenkins.local.tfbackend || exit 1
terraform init -reconfigure -input=false -lockfile=readonly \
  -backend-config=jenkins.local.tfbackend \
  -backend-config="path=$state_dir/terraform.tfstate"
test "$(terraform workspace show)" = default || exit 1
```

Reserve this command for the Jenkins deployment checkout. Start with empty
Jenkins state only for a first deployment on that daemon after verifying that
the expected resources don't already exist. On subsequent deployments, a
missing state file is a recovery condition. Never copy Windows state or use
workspace-local state as a fallback.

## Create deployment credentials

In the Jenkins folder reserved for the trusted deployment job, open
**Credentials → Add Credentials**. Alternatively, use **Manage Jenkins →
Credentials** and select the approved deployment store and domain. Create two
entries with kind **Secret text** and scope **Global** within that store.
Paste the stable secret into **Secret**, set the exact **ID**, and save:

| Credential ID | Terraform environment variable |
| --- | --- |
| `taskflow-db-password` | `TF_VAR_db_password` |
| `taskflow-jwt-secret` | `TF_VAR_jwt_secret` |

Use separate values for Jenkins and Windows. Generate Jenkins values once using
the team's approved secret manager. The backend requires a JWT secret of at
least 32 characters. Keep the database password stable for the persistent
volume and manage any later rotation deliberately. Limit deployment job
configuration and execution to trusted users.
[Jenkins credentials setup](https://www.jenkins.io/doc/book/using/using-credentials/)

Future deployment steps should bind secrets only around the operations that
need them. This example is documentation for the later deployment stage:

```groovy
withCredentials([
    string(credentialsId: 'taskflow-db-password', variable: 'TF_VAR_db_password'),
    string(credentialsId: 'taskflow-jwt-secret', variable: 'TF_VAR_jwt_secret')
]) {
    sh '''
        set +x
        umask 077
        # Run authorized Terraform deployment operations here in the later phase.
    '''
}
```

Use shell environment bindings and keep tracing and Terraform debug logs off.
[Jenkins credentials binding reference](https://www.jenkins.io/doc/pipeline/steps/credentials-binding/)

## Deployment profile and state recovery

Copy `jenkins.tfvars.example` to an ignored `jenkins.local.tfvars` on the
deployment checkout and pass it explicitly with `-var-file` for future
deployment commands. The `taskflow-jenkins` resource prefix creates a distinct
Docker network, containers, and persistent PostgreSQL volume. Check the chosen
host ports are available. Avoid auto-loaded variable files in this checkout.
Set `TF_VAR_docker_host` from the job's `DOCKER_HOST` and require both
`TF_VAR_backend_image` and `TF_VAR_frontend_image` to reference the commit tags
published by the build. Treat missing image tags as errors.

The default Jenkins profile matches the current frontend image build argument
`NEXT_PUBLIC_API_URL=http://localhost:8081`. If changing the API URL, pass the
browser-reachable URL as that Docker build argument when building the frontend
image for deployment. Next.js embeds the value in the browser bundle. Match
`frontend_origin` to the browser's frontend origin, including the port.
Terraform publishes both ports on loopback, so remote demonstrations need
explicit port forwarding or a separately configured proxy.

Every job or operator targeting this state must take the same exclusive Linux
`flock` on `/var/lib/taskflow-terraform/deploy.lock` before initialization
and hold it through the future plan, manual approval, apply, and backup. Keep
the lock held on the same host while waiting for approval. If the lock holder
exits or loses the lock, discard the saved plan and its approval and start
again under the lock. Keep the lock file
in place and release the lock by closing the file descriptor. Use a bounded
wait such as `flock -w 60` and fail if it expires. Terraform's own state-file
locking remains enabled. The outer lock serializes the entire operation
across jobs and applies to maintenance and recovery too.

Treat state, its automatic backup, lock metadata, and saved plans as sensitive.
Store them with mode `0600` under the private directory. Keep saved plans out
of Jenkins artifacts and delete them after use. While holding the shared
deployment lock, copy current state to a timestamped backup under
`backups/` and retain an encrypted copy separately. Back up PostgreSQL
separately because Terraform state records the volume rather than its data.
To recover, pause deployment jobs, take the same lock, preserve any current
state, and restore the matching backup for this daemon to the configured path
with the agent owner and mode `0600`. Review a read-only infrastructure check
before resuming deployments. Keep the database volume in place.

Phase 5B prepares the configuration and procedures. The Jenkins administrator
still needs to verify the node, create the two credentials, and provision and
test the persistent directory. Add deployment stages only after verifying
these prerequisites and the cross-job lock on the real host.
