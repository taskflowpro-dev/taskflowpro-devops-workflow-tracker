# TaskFlow Pro on Azure

This Terraform root provisions one Ubuntu 24.04 LTS VM when approved for
deployment. It defines a resource group, VNet and subnet, a NIC with an NSG
and static Standard public IPv4 address, an OS disk, and a separate 32 GiB
Standard SSD managed data disk at LUN 0. Cloud-init installs Docker Engine
and the Compose plugin from Docker's signed Ubuntu repository. It does
not start the application or initialize the data disk.
[Docker Engine installation for Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

SSH uses a public key and accepts connections only from the configured
administrator CIDRs. Inbound TCP 80 and 443 are reserved for the future HTTPS
proxy. Keep PostgreSQL, Next.js, and Spring Boot off public host ports.
This is a single-host demo with a single failure domain.

## Choose a size and check the cost

| Azure size | vCPU / RAM | When to use it |
| --- | --- | --- |
| `Standard_B2ls_v2` | 2 / 4 GiB | Default for short university demo sessions, subject to quota and availability. |
| `Standard_B2s_v2` | 2 / 8 GiB | Fallback if deployment testing shows the application needs more memory. |

These are burstable sizes. The existing Jenkins pipeline builds the images,
and the VM pulls the prebuilt images from Docker Hub. Jenkins and local
Ollama stay off the VM. Leave `OLLAMA_MODEL` unset in the Azure deployment.
[Microsoft Bsv2 specifications](https://learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/bsv2-series)

East Asia is the approved workload region. The existing `taskflow-azure-rg`
keeps its metadata in Central India using `resource_group_location`. The
Azure for Students location policy permits East Asia workload resources.
Keep that metadata override when using the existing state. For a fresh
deployment with a new resource group, omit `resource_group_location` so
both locations default to East Asia.

Use the Azure Pricing Calculator for the selected region and demo hours.
Budget for the OS disk, data disk, Standard public IPv4, and any billable disk
operations, snapshots, backups, and outbound data. Deallocate after each demo.
At East Asia retail rates, 10, 20, and 40 compute hours cost about US$9.03,
US$9.62, and US$10.79 respectively, including two 32 GiB Standard SSDs and a
static IPv4 retained all month. Usage-based charges and taxes are extra.
Recheck prices and credits before provisioning.
Deallocation stops VM compute billing. Disks and other retained resources
can still accrue charges. Check credits, quotas and availability and set a
budget alert before approving provisioning.
[Azure Pricing Calculator](https://azure.microsoft.com/en-us/pricing/calculator/) ·
[Azure Retail Prices API](https://learn.microsoft.com/rest/api/cost-management/retail-prices/azure-retail-prices) ·
[Azure VM states and billing](https://learn.microsoft.com/en-us/azure/virtual-machines/states-billing)

## Authenticate and prepare inputs

Install the [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli)
and verify it with `az version`. Sign in locally through the browser. Select
the intended subscription, then verify it is enabled:

```sh
az login
az account list --output table
az account set --subscription "<subscription-id>"
az account show --query "{id:id,name:name,state:state}" --output table
```

Use `az vm list-skus --location eastasia --size Standard_B2ls_v2 --all
--output table` and `az vm list-usage --location eastasia --output table`
to check SKU restrictions and quota. Substitute the region and size you plan
to use.

In this directory, copy `terraform.tfvars.example` to `terraform.tfvars`.
Replace the placeholder subscription ID and administrator IP range with your
own values. Use the path to your OpenSSH `.pub` file and keep its private key
on your machine. AzureRM uses the local Azure CLI login and the explicit
subscription ID in the variable file. It is configured to leave provider
registration to the subscription administrator. Have them verify that
`Microsoft.Compute` and `Microsoft.Network` are registered and that your
account can create the listed resources before any future provisioning.
[Microsoft Terraform authentication guide](https://learn.microsoft.com/en-us/azure/developer/terraform/authenticate/authenticate-to-azure)

Use this directory as the working directory or use `terraform -chdir=terraform-azure`
from the repo root. Azure state defaults to this root's own ignored
`terraform.tfstate`. Keep its working data, state, and backups separate from
`terraform/` and restrict access. The following checks only install the
provider and validate the configuration:

```sh
terraform fmt -check -recursive
terraform init -backend=false -input=false -lockfile=readonly
terraform validate
```

## Deployment plan for a later phase

Start with this memory budget for the 4 GiB demo VM:

| Service | Compose memory limit | Runtime starting point |
| --- | ---: | --- |
| Spring Boot API | 1 GiB | JVM maximum heap `-Xmx512m`, leaving room for native memory and threads |
| PostgreSQL | 768 MiB | Start with `shared_buffers=128MB` and keep the connection pool small |
| Next.js | 512 MiB | `NODE_OPTIONS=--max-old-space-size=320` |
| HTTPS proxy | 128 MiB | Track memory with the other services |

These limits total 2.375 GiB and leave about 1.625 GiB of nominal RAM for Ubuntu,
Docker, and cache. During deployment testing, measure container memory with
`docker stats --no-stream` and host memory with `free -h` at startup, idle,
and under the expected demo load. Check for OOM kills and unexpected restarts.
Adjust limits or resize only if measurements show the 4 GiB VM is insufficient.

1. **Images.** Use a deployment Compose configuration that pulls the backend
   and frontend from Docker Hub by commit-specific tag or digest. Omit
   source-build sections. The existing Jenkins frontend build uses
   `http://localhost:8081`; build a separately tagged Azure frontend image
   with `NEXT_PUBLIC_API_URL=https://<app-domain>`. Next.js embeds the URL
   at build time. Verify the image before deploying it.
2. **Data and secrets.** Identify the attached disk at LUN 0 and format it
   only after verifying it is the new, unformatted disk. Mount by filesystem
   UUID and require the mount before Compose starts so PostgreSQL cannot
   write to the OS disk after a failed mount. Bind the database data directory
   to that mount. Keep independent database backups. Store stable
   `DATABASE_PASSWORD` and `JWT_SECRET` values outside Git in a protected
   deployment environment file or a credential store. Keep them out of
   Terraform inputs and cloud-init.
3. **HTTPS and CORS.** Point a DNS name at the static IP. Terminate TLS at
   a reverse proxy, redirect HTTP, send `/api/*` to Spring Boot, and route
   page traffic to Next.js. Keep port 5432 unpublished and keep 3000 and
   8081 internal or bound to loopback. Set `FRONTEND_ORIGIN` to exactly
   `https://<app-domain>`. Keep health and management endpoints private.
4. **Jenkins.** Use a dedicated deployment SSH credential and verify the VM's
   host key. Use a stable, approved Jenkins egress IP if the agent connects
   directly over SSH. Allow access only when needed and restrict the remote
   account to the deployment commands. Pull and deploy the approved image
   versions, then verify HTTPS and application health.

Azure Phase A ends with configuration and local validation. Review the
subscription, region, cost estimate, SSH range and a Terraform plan before
authorizing any resource creation.
