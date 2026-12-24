<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

A file per zone in [`zones/`](./zones), so adding a zone is adding a file. Terraform reads the folder with
`yamldecode` and passes it to the module; the same key in two files fails the plan. The two zones
overlap on purpose: payments is part of production, and one environment may be in several zones.

[Sign in](../../README.md#before-you-use-it) to the Azure CLI as an administrator before you run it. Graph refuses an application for these
calls, so a service principal, a managed identity or a pipeline cannot plan or apply this.

As they are, the zones are empty, because Graph refuses an environment that Defender for Cloud does not
[know](../../README.md#before-you-use-it). To put Azure subscriptions in both, give each a name of your
choosing and its GUID in a file `terraform.tfvars` here, which Terraform reads and Git ignores:

```hcl
subscriptions = {
  platform = "11111111-1111-1111-1111-111111111111"
}
```

Applying without the file, or with one taken out of it, detaches what is no longer given.

An environment that belongs to one zone goes in that zone's file. With an AWS account and a GCP project
that Defender for Cloud is connected to, `payments.yaml` would read:

```yaml
zones:
  payments:
    display_name: LDO Payments
    description: What the payments team looks after, part of production.
    environments:
      payments-aws:
        kind: awsAccount
        id: "123456789012" # quoted, or YAML drops a leading zero
      payments-gcp:
        kind: gcpProject
        id: "69483221284" # the project's number, not its name
```

If Graph refuses one, the module's README says
[what to do then](../../README.md#after-graph-refuses-an-environment). Destroying the example detaches what
it attached and deletes both zones, and does nothing else to what was in them.

To try it with local state, copy `backend_override.tf.example` to `backend_override.tf`, then run
`terraform init` and `terraform plan`. A plan changes nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
