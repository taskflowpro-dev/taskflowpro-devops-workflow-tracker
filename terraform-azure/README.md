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
| `Standard_B2s_v2` | 2 / 8 GiB | Recommended starting point for light demos. Leaves room for the JVM, PostgreSQL, Next.js, and Ubuntu. |
| `Standard_B2ls_v2` | 2 / 4 GiB | Cheaper option for light use after testing memory limits, JVM heap, and concurrent requests. |
| `Standard_B4ls_v2` | 4 / 8 GiB | Consider if CPU saturation is the bottleneck. Use a non-burstable size if sustained load exhausts CPU credits. |

These are burstable sizes. Build images on Jenkins, pull them on the VM, and
leave local AI model hosting out of the demo VM's sizing budget.
[Microsoft Bsv2 specifications](https://learn.microsoft.com/azure/virtual-machines/sizes/general-purpose/bsv2-series)

Southeast Asia is a starting region. In the Azure calculator, select the exact
region, Linux SKU, and expected allocated hours, such as 40 hours for demos or
roughly 730 hours per month for continuous operation. Multiply allocated hours
by the VM hourly rate, then add the OS disk, data disk, Standard public IPv4,
and any billable disk operations, snapshots, backups, and outbound data.
Deallocation stops VM compute billing. Disks and other retained resources
can still accrue charges. Check credits, quotas and availability and set a
budget alert before approving provisioning.
[Azure Pricing Calculator](https://azure.microsoft.com/en-us/pricing/calculator/) ·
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

Use `az vm list-skus --location southeastasia --size Standard_B2s_v2 --all
--output table` and `az vm list-usage --location southeastasia --output table`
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
