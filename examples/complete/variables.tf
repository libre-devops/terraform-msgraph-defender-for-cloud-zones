variable "subscriptions" {
  description = <<DESC
Azure subscriptions to put in every zone: a name of your choosing for each, and its GUID. Defender for
Cloud has to know a subscription already, or Graph refuses it and the apply fails. Empty by default,
so that the example applies in any tenant.
DESC
  type        = map(string)
  default     = {}
  nullable    = false

  # main.tf puts both in one map, where one of the two would quietly be left out.
  validation {
    condition = alltrue([
      for zone in values(local.zones) : length(setintersection(keys(var.subscriptions), try(keys(zone.environments), []))) == 0
    ])
    error_message = "A name in subscriptions is also an environment's in the YAML. Give the subscription another name."
  }
}
