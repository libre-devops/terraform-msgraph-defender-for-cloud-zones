locals {
  files = [for f in fileset("${path.module}/zones", "**/*.{yaml,yml}") : yamldecode(file("${path.module}/zones/${f}"))]

  # Every file's zones in one map. The same key in two files fails the plan, where merge() would
  # quietly keep the last.
  zones = {
    for entry in flatten([for f in local.files : [for key, zone in f.zones : { key = key, zone = zone }]]) : entry.key => entry.zone
  }

  # Given as an input and not in the files, because their ids differ from tenant to tenant.
  subscriptions = { for name, id in var.subscriptions : name => { kind = "azureSubscription", id = id } }
}

# The YAML uses the module's input names, so it passes straight in. Every zone also gets the
# subscriptions, beside whatever environments its file gives it: one environment may be in several
# zones.
module "defender_for_cloud_zones" {
  source = "../.."

  zones = {
    for key, zone in local.zones : key => merge(zone, {
      environments = merge(local.subscriptions, try(zone.environments, {}))
    })
  }
}
