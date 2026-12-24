output "history" {
  description = <<DESC
When each zone was made and last changed, and the sign-in name of whoever did it, by zone key, as Graph
has recorded it once everything is attached.
DESC
  value = {
    for zone in keys(local.zones) : zone => {
      created_at  = try(local.tenant_zones.apply[msgraph_resource.zone[zone].id].created_at, null)
      created_by  = try(local.tenant_zones.apply[msgraph_resource.zone[zone].id].created_by, null)
      modified_at = try(local.tenant_zones.apply[msgraph_resource.zone[zone].id].modified_at, null)
      modified_by = try(local.tenant_zones.apply[msgraph_resource.zone[zone].id].modified_by, null)
    }
  }
}

output "ids" {
  description = "Map of zone key to the id Graph gave the zone."
  value       = { for zone in keys(local.zones) : zone => try(msgraph_resource.zone[zone].id, null) }
}

output "zones" {
  description = <<DESC
Every zone this module manages, by key, as a finished apply leaves it: its id, display name and Graph
address, and its environments by name, each with its kind and the id sent.
DESC
  value = {
    for zone in keys(local.zones) : zone => {
      display_name = local.display_names[zone]
      environments = { for e in local.attachments_by_zone[zone] : e.name => { id = e.sent_id, kind = e.kind } }
      id           = try(msgraph_resource.zone[zone].id, null)
      url          = try(msgraph_resource.zone[zone].resource_url, null)
    }
  }
}
