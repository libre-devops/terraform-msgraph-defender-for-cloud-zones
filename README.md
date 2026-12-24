<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform MSGraph Defender for Cloud Zones

Microsoft Defender for Cloud **zones as code**: named groups of Azure subscriptions, AWS accounts,
GCP projects and connected DevOps or registry sources, which the Defender portal calls cloud scopes,
through the Microsoft Graph beta
[`security/zones`](https://learn.microsoft.com/en-us/graph/api/resources/security-zone?view=graph-rest-beta)
API with the [Microsoft/msgraph](https://registry.terraform.io/providers/Microsoft/msgraph/latest)
provider.

[![CI](https://github.com/libre-devops/terraform-msgraph-defender-for-cloud-zones/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-msgraph-defender-for-cloud-zones/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-msgraph-defender-for-cloud-zones?sort=semver&label=release)](https://github.com/libre-devops/terraform-msgraph-defender-for-cloud-zones/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-msgraph-defender-for-cloud-zones)](./LICENSE)

---

## Overview

A zone names part of a cloud estate, so that access can be given to that part alone. It belongs to
the tenant and holds environments: Azure subscriptions, AWS and GCP accounts, projects and
organisations, and connected Azure DevOps, GitHub, GitLab, Docker Hub and JFrog sources. A tenant
starts with no zones, an environment is in none until it is attached, and one environment
[can be in several](https://learn.microsoft.com/en-us/graph/api/resources/security-zone?view=graph-rest-beta).

This module makes the zones and attaches their environments. The Defender portal has them under **System** >
**Permissions** > **Microsoft Defender XDR** > **Scopes**. It gives nobody access: a role is given over a zone in
[Defender's Unified RBAC](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal).

Graph takes these calls only from a signed-in person, so this cannot run from a pipeline. Read
[Before you use it](#before-you-use-it) first.

## Usage

The input is a plain Terraform map. Keep it in YAML and pass it in with `yamldecode`: zones are then
easy to read and review, and a schema checks them in the editor and in CI. The YAML uses the module's
own input names, so it goes straight in.

```yaml
# zones/production.yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/libre-devops/terraform-msgraph-defender-for-cloud-zones/main/schema/zones.schema.json
zones:
  production:
    display_name: Production
    description: Everything that serves customers.
    environments:
      platform:
        kind: azureSubscription
        id: 11111111-1111-1111-1111-111111111111
      payments-aws:
        kind: awsAccount
        id: "123456789012"
      data-gcp:
        kind: gcpProject
        id: "69483221284" # the project's number, not its name
```

```hcl
terraform {
  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}

module "defender_for_cloud_zones" {
  source  = "libre-devops/defender-for-cloud-zones/msgraph"
  version = "~> 1.0"

  zones = yamldecode(file("${path.module}/zones/production.yaml")).zones
}
```

Put your own ids in first. Applied, this makes the zone and puts the three environments in it. Graph refuses one that
[Defender does not know](#before-you-use-it), and the apply then fails and [leaves the zone](#after-graph-refuses-an-environment).

The same module block in Terraform alone:

```hcl
module "defender_for_cloud_zones" {
  source  = "libre-devops/defender-for-cloud-zones/msgraph"
  version = "~> 1.0"

  zones = {
    production = {
      display_name = "Production"
      description  = "Everything that serves customers."
      environments = {
        platform     = { kind = "azureSubscription", id = "11111111-1111-1111-1111-111111111111" }
        payments-aws = { kind = "awsAccount", id = "123456789012" }
        data-gcp     = { kind = "gcpProject", id = "69483221284" }
      }
    }
  }
}
```

The keys (`production`, `payments-aws`) are yours to choose, and are how Terraform tells one zone or
environment from another. To rename a zone, change its `display_name` and leave its key alone.

Terraform drops a key it does not know without a word, in HCL as well as in YAML. With a misspelt
`environments` the zone is empty, and an apply detaches whatever Terraform had attached to it. With a misspelt
`description` it gets the default one. [The schema](#checking-the-yaml-before-terraform) finds the misspelling
in YAML, and nothing finds it in HCL. A misspelt `kind` or `id` is reported as missing.

A plan shows two resources for each zone, `terraform_data.zone` with its checks and `msgraph_resource.zone`, and three
for each environment: `terraform_data.environment` with its checks, `msgraph_resource_action.attach`, and
`msgraph_resource_action.detach`, which calls Graph only when the environment is removed or changed. One more,
`terraform_data.guard`, checks the entries against each other.

| Change | Graph |
| ------ | ----- |
| a zone added | `POST security/zones` with its name and description |
| `display_name` or `description` changed | `PATCH security/zones/{id}`. The id stays the same |
| an environment added | `POST security/zones/{id}/environments` with its `id` and `kind` |
| an environment removed | `DELETE security/zones/{id}/environments/{environment}`, once [an apply has succeeded](#after-graph-refuses-an-environment) since it was attached |
| an environment's `id`, `kind` or key changed | the `DELETE`, then the `POST` |
| an attached environment's `id` not known at plan | the `DELETE`, then the `POST`, even if the `id` turns out to be the same |
| a zone removed, or everything destroyed | the `DELETE` for each environment, then `DELETE security/zones/{id}` |
| a zone's key changed | the zone removed, as above, and another made with a new id |
| `timeouts`, `ignore_missing_property` or `api_version` changed | nothing. The plan shows an update in place for each zone, and the apply reads it again |
| an `id` marked as sensitive, or no longer | nothing. The plan shows an update in place for its attach and its detach step |
| every plan | `GET security/zones`, and for each zone already applied `GET security/zones/{id}` and `GET security/zones/{id}/environments` |

### Remove a zone or an environment

Take it out of `zones` and apply. If you use `-target`, name the whole module, `module.defender_for_cloud_zones`. To
detach one environment by hand, name its detach step, and take it out of `zones` before the next apply. An apply before
that makes the step again, and taking the environment out later then fails with a `404`:

```bash
terraform destroy -target='module.defender_for_cloud_zones.msgraph_resource_action.detach["production/payments-aws"]'
```

Windows PowerShell 5.1 drops the inner quotes of an address, here and in every command below. There, write each one
as `\"`.

**Never name anything else in the module with `-target`, such as a zone or an attach step.** Terraform orders whole
resources and not their entries, so:

- `terraform destroy` detaches every environment of every zone, and with a `terraform_data` address it deletes every
  zone as well. To get the environments back, apply, and [attach again](#attach-an-environment-again) what that apply
  says is not attached.
- `terraform apply` deletes a zone that you took out and does not detach what is in it. The next apply fails with a
  `404`: [get past it](#get-past-a-detach-that-graph-refuses).

`-replace` on a detach step detaches the environment and does not attach it again. Name its attach step in place of it.

### Use a zone in another resource

Refer to `module.defender_for_cloud_zones.ids["production"]`, and do not name this module in `depends_on`.

A resource with `create_before_destroy` can read every output. Terraform gives that setting to everything such a
resource depends on, so a zone whose key changes is then made again before the old one is deleted. The apply can warn of
another zone with this name. That is the old one, and the next plan no longer has the warning.

With `depends_on` the setting reaches the detach as well, and the calls run the wrong way round: an environment whose
key changes is attached a second time, and then detached.

| If Graph | What happens |
| -------- | ------------ |
| takes the second attach | The environment ends up detached. The apply succeeds and may not warn. The next plan does |
| refuses it | Every apply fails. Detaching the environment in the portal does not help: the next apply attaches it, and then detaches it |

Terraform keeps this order in the state, so do not change a key in the apply that takes `depends_on` out. To put it
right:

1. Give `zones` the keys of the last apply that succeeded.
2. Take `depends_on` out, and apply.
3. [Attach again](#attach-an-environment-again) what that apply says is not attached.
4. Only now change a key.

## Changes made in the portal

Terraform puts a zone's name and description back. It only warns about environments: each is attached and
detached with a single call, and the provider does not check afterwards whether it is still there.

| In the portal | What Terraform does | What to do |
| ------------- | ------------------- | ---------- |
| A zone given another name or description | The plan shows it and the apply puts it back | Nothing |
| An environment detached | Every plan and apply warns that it is not attached. An apply does not attach it | [Attach it again](#attach-an-environment-again) |
| An environment attached | Every plan and apply warns that it is not in the configuration | Detach it in the portal, then add it to `zones` if it belongs there |
| A zone deleted | The apply fails with `404 Not Found`, if the zone had environments | [Get past it](#get-past-a-detach-that-graph-refuses) |
| A zone made with a name that `zones` gives | Every plan and apply warns, with its id | [Zones that exist already](#zones-that-exist-already) |

The portal can also put [a Kubernetes cluster, a registry or a repository](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#supported-environment-primitives-current)
in a zone. Graph has no `kind` for these, so `zones` cannot have one. Keep them in a zone that Terraform does not manage.

A plan compares `zones` with the tenant as it is, and an apply with the tenant as it leaves it. A plan that renames a
zone, or puts its name back, says nothing about that zone's environments. A plan with something to change can end with
the warning `Check block assertion known after apply`: it cannot compare yet. In both cases the apply does.

**When a first plan ends with that warning for `tenant_matches`, the tenant already has a zone with one of these
names**, unless another resource makes a `display_name` in the same run or the module block has `depends_on`. Look for
that zone, and [import it](#zones-that-exist-already) before you apply.

### Attach an environment again

The warning gives the command, with a placeholder for the name of your module block:

```bash
terraform apply -replace='module.defender_for_cloud_zones.msgraph_resource_action.attach["production/payments-aws"]'
```

If an apply gave the warning, run `terraform plan` first and see whether it still does. Graph's list can lag behind an
attach that worked, and a second one may be refused.

## When Graph refuses a call

| The apply stops with | Why | What to do |
| -------------------- | --- | ---------- |
| `400 Environment with id ... does not exist for TenantId` | Defender does not know the environment. A subscription most likely needs [a paid plan, a prepared tenant and up to 24 hours](#before-you-use-it) | [Correct it, or take it out](#after-graph-refuses-an-environment) |
| An error from a `POST` for an environment that the zone holds | It was attached in the portal, or by an apply whose answer or state was lost | [Detach it and apply](#attach-an-environment-that-the-zone-already-holds), unless another resource [names this module in `depends_on`](#use-a-zone-in-another-resource) |
| `waiting for creation of security/zones` | The apply was cancelled, or ran out of its `create` timeout, after Graph had made the zone. It is not in the state, and a destroy leaves it | [Import it](#zones-that-exist-already), or delete it in the portal. An apply before that makes another |
| `404 Not Found` from a `DELETE` | The environment is not attached any more, or its zone is gone. The same happens after a `DELETE` that worked and whose answer was lost | [Get past it](#get-past-a-detach-that-graph-refuses) |
| `400 Resource not found for the segment` from a `DELETE` | The environment's id holds a slash | [Detach it in the portal, and get past it](#get-past-a-detach-that-graph-refuses) |
| `401` with `TokenIssuedBeforeRevocationTimestamp` | Your sign-in was revoked. The Azure CLI goes on using a token from before that for up to a day, even after a new `az login` | `az logout`, then [sign in](#before-you-use-it) |

### After Graph refuses an environment

The zone is kept, and so is every environment Graph did accept. Correct the refused one, or take it out of
`zones`, and apply until that succeeds. Only then take out or change anything else, or destroy.

The order matters because Terraform records how to detach the environments of an apply only once all of them
are attached. Until then, nothing detaches one that was new or changed in the failed apply. Taken out of
`zones`, it stays attached in Defender. The first apply that succeeds, and every plan after it, warns that it
is attached and is not in the configuration: detach it in the portal. If its whole zone is taken out or
destroyed, Terraform deletes the zone without detaching it, so do that in the portal first.

If the refused one had another `id` before, and that one was attached, it is detached by now. Put the old
`id` back and apply to attach it again.

### Attach an environment that the zone already holds

Detach it in the Defender portal, then apply. The apply attaches it and records how to detach it. Terraform
cannot import it instead, because nothing in Terraform stands for the environment itself.

### Get past a detach that Graph refuses

Graph answers `404` when the environment was detached in the portal and then taken out of `zones`, and when its zone
was deleted there. It answers `400` when the environment's id [holds a slash](#what-the-beta-api-does), such as the
GitLab group `libre-devops/platform`. Detach that one in the portal.

Let the apply fail, because every other detach in it then runs. When these are the only errors left, make Terraform
forget the steps that failed, and no others, and apply again. The error has only the ids: the `Destroying...` line with
the same ids has the key. For one environment:

```bash
terraform state rm 'module.defender_for_cloud_zones.msgraph_resource_action.detach["production/payments-aws"]'
terraform apply
```

For every environment of a deleted zone, by the zone's key:

```bash
terraform state list module.defender_for_cloud_zones.msgraph_resource_action.detach | grep -F '["production/' | while read -r step; do
  terraform state rm "$step"
done
terraform apply
```

In PowerShell:

```powershell
terraform state list module.defender_for_cloud_zones.msgraph_resource_action.detach |
  Where-Object { $_.Contains('["production/') } |
  ForEach-Object { terraform state rm $_ }
terraform apply
```

In Windows PowerShell 5.1, write `$_.Replace('"', '\"')` in place of the last `$_`.

Only the apply changes anything in Defender. A deleted zone that is still in `zones` is made again, with a new id
and its environments. If it was `terraform destroy` that failed, run that again in place of the apply.

## Zones that exist already

Graph lets two zones have one name. So where a zone exists already, the first apply makes a second one beside
it, and only then warns, with the id of the other. The same happens when the state is lost, when an apply is stopped
or runs out of its `create` timeout while it makes a zone, and when Graph makes a zone but its answer does not arrive:
the provider then sends the call again. The first plan gives one sign of it: it ends with the warning
[`Check block assertion known after apply`](#changes-made-in-the-portal) for `tenant_matches`.

To manage the zone that was there, import it before the first apply.
`az rest --url https://graph.microsoft.com/beta/security/zones` lists the zones with their ids. If Terraform has made a
second one by now, take yours out of `zones` and apply, which deletes it, and then put it back together with the import:

```hcl
import {
  to = module.defender_for_cloud_zones.msgraph_resource.zone["production"]
  id = "security/zones/05cfec937c214892a14448562ef4bf4a?api-version=beta"
}
```

Write the id exactly as the list has it, because Graph does not find one with hyphens or in capitals. Look at the name
beside it there: the plan does not show the name that the zone has now, and the apply gives it yours. After that apply,
even one that fails, another id in the `import` block changes nothing until you make Terraform
[forget the zone](#keep-a-zone-that-terraform-no-longer-manages).

The zone keeps its id. The apply sends its name and description, so one you give no `description` becomes
`Managed by Terraform`. Its environments are attached already, so
[detach each in the portal](#attach-an-environment-that-the-zone-already-holds) before the apply. That takes
them from everyone who has a role over the zone, and once the apply has attached them again the portal can
take [hours](#before-you-use-it) to show them.

If nobody has a role over the zone that was there, delete that one in the portal instead, and keep the new
one.

### Keep a zone that Terraform no longer manages

A zone that is taken out of `zones` is deleted, also one that was imported by mistake. To keep it, make Terraform forget it
and its detach steps first. Then take it, and its `import` block, out of the configuration:

```bash
terraform state rm 'module.defender_for_cloud_zones.msgraph_resource.zone["production"]'
terraform state list module.defender_for_cloud_zones.msgraph_resource_action.detach | grep -F '["production/' | while read -r step; do
  terraform state rm "$step"
done
```

In PowerShell, use [the loop above](#get-past-a-detach-that-graph-refuses) without its last line. Nothing is sent to
Defender, and the environments stay attached. So a zone that was imported by mistake keeps your name and description, and
what Terraform attached to it: put its own back in the portal, and detach the rest there.

## Rename an environment's key

Changing a key in `zones` detaches the environment and attaches it again, and the portal can take
[hours](#before-you-use-it) to show it again to the people who have a role over the zone. To leave Defender
alone, add three `moved` blocks in the same change. Nothing is sent to Graph:

```hcl
moved {
  from = module.defender_for_cloud_zones.terraform_data.environment["production/payments-aws"]
  to   = module.defender_for_cloud_zones.terraform_data.environment["production/payments"]
}

moved {
  from = module.defender_for_cloud_zones.msgraph_resource_action.attach["production/payments-aws"]
  to   = module.defender_for_cloud_zones.msgraph_resource_action.attach["production/payments"]
}

moved {
  from = module.defender_for_cloud_zones.msgraph_resource_action.detach["production/payments-aws"]
  to   = module.defender_for_cloud_zones.msgraph_resource_action.detach["production/payments"]
}
```

Leave none out. Without the one for `msgraph_resource_action.detach` the environment is detached and not attached again,
and the apply warns of it.

## What the plan refuses

The plan reports every problem it can see in one run, each with the zone and the environment it is in:

- a zone with nothing after its key
- a blank name or description, a name over 1,024 characters, or a description over 255
- a name with anything in it but A to Z, a to z, 0 to 9, spaces, hyphens and underscores. A zone without a
  `display_name` has its key for a name
- an environment without a kind or an id, or with a kind Graph does not list
- an Azure subscription's id that is not a GUID, alone or as `/subscriptions/<GUID>`
- the same kind and id twice in one zone, ignoring case
- more than 1,000 zones, or more than 1,000 environments in a zone
- two environments that would have one key in state: `a/b` with `c`, and `a` with `b/c`

The limits and the kinds are the documented ones for
[a zone](https://learn.microsoft.com/en-us/graph/api/resources/security-zone?view=graph-rest-beta),
[creating one](https://learn.microsoft.com/en-us/graph/api/security-security-post-zones?view=graph-rest-beta) and
[attaching an environment](https://learn.microsoft.com/en-us/graph/api/security-zone-post-environments?view=graph-rest-beta).
What a name may hold is not documented, and is [what Graph took](#what-the-beta-api-does).

A value of the wrong type, such as a list where `environments` is a map, stops Terraform before any of these checks. The
error names the zone and the property.

A `retry_error_message_regex` is checked as well. It must not match an answer that worked, by its
address, its status, the name of a property in Graph or a kind. Nor may it match a 404, which is how Graph says that a
zone or an environment is gone. One that matches a name or an id of your own still passes, and repeats the call until
its timeout.

It warns, without failing, when:

- two zones share a name, which Graph allows
- an AWS account's id is not a 12 digit number, or a GCP project's is not a number
- an id holds a slash and is not a subscription's, because Graph may attach it and then not find it to
  detach it
- one id is given under two kinds in one zone, because Graph finds an environment by its id alone and may
  detach the wrong one
- [what is in the tenant](#changes-made-in-the-portal) is not what `zones` gives

**An id made in the same run** is not known at plan. So the apply checks it, and whether its zone has the same
environment twice. A first apply does that before it changes anything in Defender. A later one first detaches every
environment that it [changes](#usage), this one included. If the check then fails they stay detached, until you correct
the id and apply again.

**An id can be sensitive, but it does not stay hidden.** The messages above name the environment by its key, and only
the plan that adds it hides its id. That apply and every run after it print the id, because it is part of the detach
step's own id. An error from Graph shows it too, and so does the warning about an environment that is attached and is
not in `zones`. Mark the id and not the zone or the map around it, which Terraform needs for its keys. An output that
passes `zones` on has to be marked `sensitive` as well.

## Checking the YAML before Terraform

[`schema/zones.schema.json`](./schema/zones.schema.json) refuses a misspelt key, a number without quotes, and
what the plan refuses, in the editor and in CI. Without quotes Terraform reads `012345678901` as a number, and
loses the leading zero. Where a zone's key cannot be a zone's name, the schema wants a `display_name`. It cannot compare
one entry with another, so it leaves to the plan an environment that is given twice and two keys that would be one in
state. The same key twice in one file is the other way round: both tools below report it, and Terraform keeps the last
without a word.

The schema wants at least one zone in a file. To remove a file's last zone, remove the file, and take `zones` out of the
module block if the block reads that file alone.

`terraform init` puts the schema in the module's folder. With [ldo](https://github.com/libre-devops/ldo-cli):

```bash
ldo yaml check zones/ --strict --schema .terraform/modules/defender_for_cloud_zones/schema/zones.schema.json
```

With [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers):

```powershell
$schema = './.terraform/modules/defender_for_cloud_zones/schema/zones.schema.json'
if (-not (Test-LdoYaml -Path ./zones -SchemaPath $schema -Strict -Quiet)) { throw 'The YAML does not match the schema.' }
```

`-Quiet` answers true or false. Without it `Test-LdoYaml` lists the problems, and a pipeline step still passes.

In this repository, `just yaml` runs both over the examples, as CI does on Linux and Windows.

## Testing a configuration that uses this module

`terraform test` can plan your configuration without a tenant, and fails on whatever the plan refuses:

```hcl
# tests/zones.tftest.hcl
mock_provider "msgraph" {}

run "plan" {
  command = plan
}
```

- **Name `Microsoft/msgraph` in `required_providers`**, as under [Usage](#usage), and also in any helper module
  that a test runs. Without it the mock does not apply, and the helper module calls Graph with your own sign-in.
- **Mock every other provider too**, with `mock_provider "azurerm" {}` for example. One that is not mocked signs in.
- **Write `command = plan` in each `run` block.** The default is `apply`.
- **A warning fails a test**, and a test cannot expect one from inside a module. So the configuration must have
  nothing that [the plan warns about](#what-the-plan-refuses).
- **A warning that the plan cannot decide fails it too.** That is so when another resource makes a
  `display_name`, or the `id` of anything but an Azure subscription, in the same run. Give the test that value: an
  `override_resource` block for the other resource, with `override_during = plan`. A `depends_on` in the module
  block does it as well, so [give the module a value instead](#before-you-use-it).

## Before you use it

- **Sign in as a person.** Graph refuses an application for every one of these calls, even the list, so
  a service principal, a managed identity or a GitHub Actions workflow cannot plan or apply this. The
  documented permissions, `Zone.Read.All` and `Zone.ReadWrite.All`, are not in Microsoft Graph's list, so
  nobody can grant them. Sign in to the right tenant, as an administrator there, and unset any `ARM_*` variable
  that selects an application:

  ```bash
  az login --allow-no-subscriptions --tenant <tenant id>
  ```

  An administrator often has no role on a subscription, and the Azure CLI [needs the first option](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/guides/azure_cli) then.
  Without the second, the provider takes the Azure CLI's default tenant.
- **Who may write zones.** A Global Administrator can list, create, change and delete them this way.
  [Security Administrator](https://learn.microsoft.com/en-us/graph/api/security-security-post-zones?view=graph-rest-beta#permissions)
  is documented as enough. In the portal, only a Global Administrator has
  [full rights over cloud scopes](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#frequently-asked-questions).
- **A plan that works does not show that you may write zones.** A plan only reads, and
  [Security Reader or Global Reader](https://learn.microsoft.com/en-us/graph/api/security-security-list-zones?view=graph-rest-beta#permissions)
  should be enough for that.
- **Keep zones in a stack of their own.** Anything else in the same stack would need a person to apply
  it too.
- **Give the module a value of another resource, not `depends_on`.** With `depends_on` in its module block, and a
  change to make in what it names, Terraform reads the tenant only during the apply. The plan then compares
  nothing with `zones`, and shows `history` as `(known after apply)`.
- **A resource with `create_before_destroy` must not name this module in `depends_on`.** An environment whose key
  changes can then [end up detached](#use-a-zone-in-another-resource).
- **Defender has to know an environment first.** Graph refuses one that it does not know, and the apply fails:

  ```text
  Environment with id /subscriptions/11111111-1111-1111-1111-111111111111 does not exist for TenantId: ...
  ```

  Look before you apply: under **Assets** > **Cloud** in the Defender portal, the environment filter
  [lists the ids](https://learn.microsoft.com/en-us/azure/defender-for-cloud/defender-portal/integration-faq#how-do-i-find-environment-ids-for-cloud-scopes-preview) of the
  environments that Defender has.

  The Defender portal shows a subscription once:

  - it has [at least one paid Defender for Cloud plan](https://learn.microsoft.com/en-us/azure/defender-for-cloud/defender-portal/integration-faq).
    With only the free foundational CSPM it
    [is not displayed](https://learn.microsoft.com/en-us/azure/defender-for-cloud/defender-portal/known-limitations)
  - the tenant [was prepared](https://learn.microsoft.com/en-us/azure/defender-for-cloud/defender-portal/defender-for-cloud-defender-portal)
    under **Cloud security** > **Overview** > **Prepare my tenant**. The data can take up to 24 hours to appear

  An AWS account, or anything else outside Azure, has to be
  [connected](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#prerequisites) to Defender for Cloud.

  On a live tenant Graph refused an AWS account that was not connected. It also refused a subscription with only
  the free plans, although Defender for Cloud assessed it and it was in Defender's exposure graph. Whether the
  above is enough is not known, because Graph has not accepted an environment yet. What to do after a refusal is
  under [After Graph refuses an environment](#after-graph-refuses-an-environment).
- **Do not connect a subscription in the Defender portal for this alone.** Its
  [connector](https://learn.microsoft.com/en-us/azure/defender-for-cloud/defender-portal/connect-azure-environments-defender-portal)
  is for managing the plans there, and replaces the access to cloud security that the subscription has now.
- **Cloud scopes are in preview, and are activated once.** A role can be given over a zone only after an
  administrator has [activated cloud scopes](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#2-activate-cloud-scopes-one-time)
  for the tenant, with a wizard in the Defender portal. That cannot be undone.
- **A change of environments changes what people see.** Putting an environment in a zone, or taking one out,
  changes the access of everyone who has a role over the zone. The portal can take
  [8 to 10 hours](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#cloud-scope-updates-may-take-time-to-appear-in-filtering)
  to show it in its filters and scoped views, which may be incomplete or empty until then.
- **Beta.** These calls are only in Graph beta and may change. They are in the
  [global cloud only](https://learn.microsoft.com/en-us/graph/api/security-security-post-zones?view=graph-rest-beta),
  not in the US Government or China clouds. No licence is named for them. The API is newer than the portal's
  documentation, which still says that [there is none](https://learn.microsoft.com/en-us/azure/defender-for-cloud/cloud-scopes-unified-rbac?pivots=defender-portal#known-issues--limitations).
- **Destroy** detaches the environments that Terraform attached and then deletes the zones. The subscriptions,
  accounts and projects are not touched. In the portal, first detach what Terraform does not: an environment that
  was attached there, and one that is
  [new or changed since the last apply that succeeded](#after-graph-refuses-an-environment). Whether Graph
  deletes a zone that still holds something is not known.
- **State holds names**: of every zone in the tenant, and the sign-in name of whoever made and last changed it.
  The `history` output has them for these zones.
- **A very large zone is slow.** Terraform's own work grows faster than the number of environments. A few
  hundred are quick. A zone near the limit of 1,000 takes several minutes to apply, and longer to destroy.

## What the beta API does

Seen on one tenant on 24 December 2026, signed in as a Global Administrator, by calling Graph directly and by running
this module and both examples. Any of it may change without notice.

| What Graph does | What you would see | What the module does |
| --------------- | ------------------ | -------------------- |
| Keeps the old description when it is sent an empty one or a null, and answers `200` | A description that will not go away | Always sends one, `Managed by Terraform` when none is given, and refuses a blank one |
| Refuses a name with an accented letter, a dot, a bracket or any other character that is not A to Z, a to z, 0 to 9, a space, a hyphen or an underscore | `400 Display name can only contain alphanumeric characters, spaces, hyphens, and underscores` | [Refuses it in the plan](#what-the-plan-refuses) |
| Decodes an encoded slash before it reads an address, so an address cannot hold `/subscriptions/<GUID>` | `400 Resource not found for the segment` | Detaches a subscription by its GUID alone, which Graph reads as `/subscriptions/<GUID>`, and warns of any other id with a slash |
| Refuses a new zone that is sent together with an environment that Defender does not know, and makes the zone all the same without giving its id | A zone in the portal that is in nobody's state | Makes the zone first, then attaches each environment |

It also let two zones have [the same name](#zones-that-exist-already), refused
[an environment that Defender does not know](#before-you-use-it), and answered `404` to the detach of
[one that is not attached](#get-past-a-detach-that-graph-refuses).

It took a name of 3,000 characters and a description of 5,000. The plan keeps to the
[documented](https://learn.microsoft.com/en-us/graph/api/resources/security-zone?view=graph-rest-beta) 1,024 and 255,
which Graph may enforce one day.

The list of zones showed each change within half a second. If it ever takes longer, an apply can warn of a zone that it
has just deleted, or leave the `history` of a new one empty. The next plan has both right.

Not tested on a live tenant yet:

- Attaching an environment. Graph has not accepted one yet, so what follows from it is untested too: how
  soon the zone's list shows it, detaching it, what Graph answers when it is attached twice, whether it
  takes one id under two kinds for two environments, and which of them a detach then removes. The module
  does these as [documented](https://learn.microsoft.com/en-us/graph/api/resources/security-environment?view=graph-rest-beta),
  but for the detach of a subscription: the documented address holds its encoded path, which Graph refuses.
- A tenant with 1,000 zones, a zone with 1,000 environments, and one environment in several zones.
- Attaching several environments to one zone at once. Terraform sends up to ten calls together. If Graph
  cannot take that, `terraform apply -parallelism=1` sends them one at a time.
- Whether attaching an environment counts as a change to its zone. `history` is read after the attach, so
  that it is right either way.
- Deleting a zone that still holds an environment.
- What Graph lists for something in a zone that it has no `kind` for, such as a Kubernetes cluster.
- Detaching an environment whose id holds a slash. With the slash encoded once, Graph refuses the address.
  Encoded twice, as `%252F`, it answered `404` for an environment that was not there, so that may work.
- What makes Defender know an environment: whether a paid plan and a prepared tenant are enough for a
  subscription or it has to be connected in the Defender portal too, and whether a connection to Defender for
  Cloud is enough for anything else.
- Whether Security Administrator is enough to write zones, and Security Reader or Global Reader to plan.
- Giving a role over a zone, what a person who has it can then see, and what becomes of it when the
  zone is deleted.

## Examples

- [`examples/minimal`](./examples/minimal): one YAML file with one zone. It holds no environments until
  you give some subscriptions.
- [`examples/complete`](./examples/complete): a folder of YAML with a file per zone, and subscriptions
  that every zone shares.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just` or `uv tool install rust-just`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just yaml` (the YAML files against the
schema; needs uv), and `just docs`. Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

CI runs the offline checks only, because Graph refuses the application a GitHub Actions workflow signs in
as. `just plan`, `just apply`, `just destroy` and `just e2e` use your own Azure CLI sign-in.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_msgraph"></a> [msgraph](#requirement\_msgraph) | >= 0.6.0, < 1.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_msgraph"></a> [msgraph](#provider\_msgraph) | >= 0.6.0, < 1.0.0 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [msgraph_resource.zone](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/resources/resource) | resource |
| [msgraph_resource_action.attach](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/resources/resource_action) | resource |
| [msgraph_resource_action.detach](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/resources/resource_action) | resource |
| [terraform_data.environment](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.guard](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.zone](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [msgraph_resource.environments](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/data-sources/resource) | data source |
| [msgraph_resource.zones_after](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/data-sources/resource) | data source |
| [msgraph_resource.zones_before](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/data-sources/resource) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_api_version"></a> [api\_version](#input\_api\_version) | Microsoft Graph API version for every call. Defender for Cloud zones are beta only, so the default<br/>is beta; move to v1.0 when Microsoft promotes the API. An environment is detached with the version it<br/>was attached with, so changing this detaches nothing. | `string` | `"beta"` | no |
| <a name="input_ignore_missing_property"></a> [ignore\_missing\_property](#input\_ignore\_missing\_property) | Whether a property this module sends, and Graph leaves out of what it returns, counts as unchanged.<br/>True, the provider's default, is the safe choice while the API is in beta. False shows a change on<br/>every plan if Graph drops something it was sent. | `bool` | `true` | no |
| <a name="input_retry_error_message_regex"></a> [retry\_error\_message\_regex](#input\_retry\_error\_message\_regex) | Regular expressions for answers from Graph to retry on, beyond the errors the provider always retries<br/>(408, 429 and 5xx). Null or an empty list retries only those. The provider tests them against every answer,<br/>one that worked included, with its address and body, so match the words of one error. A 404 cannot be one: it is<br/>how Graph says that a zone or an environment is gone. They are used for reading the lists back and for detaching an<br/>environment, which keeps the ones it was attached with, and never to make, change or attach anything again. | `list(string)` | `null` | no |
| <a name="input_timeouts"></a> [timeouts](#input\_timeouts) | Timeouts for each call's create, read, update and delete, as Go durations such as 5m. Unset keys use<br/>the provider's defaults. An environment keeps the values it was attached with. A plan reads each zone with<br/>the read timeout of the last apply: if that proves too short, set a longer one and run<br/>terraform apply -refresh=false once. | <pre>object({<br/>    create = optional(string)<br/>    delete = optional(string)<br/>    read   = optional(string)<br/>    update = optional(string)<br/>  })</pre> | `{}` | no |
| <a name="input_zones"></a> [zones](#input\_zones) | The Defender for Cloud zones to make, keyed by a stable name of your choosing. The key keeps a zone's<br/>place in state: renaming it deletes the zone and makes another, with a new id. To rename a zone,<br/>change display\_name.<br/><br/>- display\_name: the zone's name in the portal, up to 1,024 characters. Graph takes only A to Z, a to z,<br/>  0 to 9, spaces, hyphens and underscores in it. Default the key.<br/>- description: up to 255 characters. Graph keeps the old text when it is sent an empty one, so this<br/>  cannot be blank, and taking it out goes back to the default, "Managed by Terraform".<br/>- environments: what is in the zone, up to 1,000 entries, keyed by a stable name of your choosing.<br/>  One environment may be in several zones, and once in each. Renaming a key detaches the environment<br/>  and attaches it again. Every entry needs a kind and an id:<br/>  - kind: azureSubscription, awsOrganization, awsAccount, gcpOrganization, gcpProject,<br/>    dockersHubOrganization, devOpsConnection, azureDevOpsOrganization, gitHubOrganization,<br/>    gitLabGroup or jFrogArtifactory.<br/>  - id: for an Azure subscription its GUID, alone or as /subscriptions/<GUID>. For any other kind the<br/>    id its own platform gives it: an AWS account's number, or a GCP project's number and not its name.<br/>    It may come from a resource made in the same run. It may be sensitive, but only the plan that adds the<br/>    environment hides it, and every run after that prints it. Mark the id and not the zone or the map around<br/>    it, which Terraform needs for its keys. | <pre>map(object({<br/>    display_name = optional(string)<br/>    description  = optional(string, "Managed by Terraform")<br/>    environments = optional(map(object({<br/>      kind = optional(string)<br/>      id   = optional(string)<br/>    })), {})<br/>  }))</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_history"></a> [history](#output\_history) | When each zone was made and last changed, and the sign-in name of whoever did it, by zone key, as Graph<br/>has recorded it once everything is attached. |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of zone key to the id Graph gave the zone. |
| <a name="output_zones"></a> [zones](#output\_zones) | Every zone this module manages, by key, as a finished apply leaves it: its id, display name and Graph<br/>address, and its environments by name, each with its kind and the id sent. |
<!-- END_TF_DOCS -->
