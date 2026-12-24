<!--
  Header for the minimal example README. Edit this file, then run `just docs`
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

# Minimal example

One YAML file, [`zones/production.yaml`](./zones/production.yaml), read with `yamldecode`: a single
Defender for Cloud zone with nothing in it.

[Sign in](../../README.md#before-you-use-it) to the Azure CLI as an administrator before you run it. Graph refuses an application for these
calls, so a service principal, a managed identity or a pipeline cannot plan or apply this.

To put Azure subscriptions in the zone, give each a name of your choosing and its GUID in a file
`terraform.tfvars` here, which Terraform reads and Git ignores:

```hcl
subscriptions = {
  platform = "11111111-1111-1111-1111-111111111111"
}
```

Applying without the file, or with one taken out of it, detaches what is no longer given.

Defender for Cloud has to know a subscription already, or Graph refuses it and the apply fails. The
module's README says [what that takes](../../README.md#before-you-use-it) and
[what to do after a refusal](../../README.md#after-graph-refuses-an-environment). Destroying the example
detaches the subscriptions it attached and deletes the zone, and does nothing else to them.

To try it with local state, copy `backend_override.tf.example` to `backend_override.tf`, then run
`terraform init` and `terraform plan`. A plan changes nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
