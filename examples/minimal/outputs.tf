output "ids" {
  description = "Map of zone key to the id Graph gave the zone."
  value       = module.defender_for_cloud_zones.ids
}

output "zones" {
  description = "Each zone, with its name, id, Graph address and environments."
  value       = module.defender_for_cloud_zones.zones
}
