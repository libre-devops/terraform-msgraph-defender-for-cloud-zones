locals {
  zones = yamldecode(file("${path.module}/zones/production.yaml")).zones

  # Given as an input and not in the file, because their ids differ from tenant to tenant.
  subscriptions = { for name, id in var.subscriptions : name => { kind = "azureSubscription", id = id } }
}

# The YAML uses the module's input names, so it passes straight in, with the subscriptions beside
# whatever environments the file gives a zone.
module "defender_for_cloud_zones" {
  source = "../.."

  zones = {
    for key, zone in local.zones : key => merge(zone, {
      environments = merge(local.subscriptions, try(zone.environments, {}))
    })
  }
}
