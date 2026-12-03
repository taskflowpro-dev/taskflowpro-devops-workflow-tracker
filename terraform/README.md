# Terraform validation

On Windows with Docker Desktop, the Docker provider defaults to
`npipe:////./pipe/docker_engine`. Keep local variable values in the ignored
`terraform.tfvars` file. Keep state and saved plans local as well.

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
version or agent architecture. Deployment, deployment credentials, and shared
state management belong to a later phase. Keep the Windows state out of Jenkins.

Both images are built and pushed with the short commit SHA. Jenkins also tags
and pushes `latest` when the checkout reports `origin/main`, HEAD matches its
local remote-tracking ref, and the job has no pull request or tag metadata.
When `BRANCH_NAME` is present it must also be `main`. Feature, pull request,
tag, and ambiguous checkouts publish commit tags only. A main job using a
custom refspec must fetch `refs/heads/main` into `refs/remotes/origin/main`
to qualify.
