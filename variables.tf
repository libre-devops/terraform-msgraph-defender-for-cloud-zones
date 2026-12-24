variable "api_version" {
  description = <<DESC
Microsoft Graph API version for every call. Defender for Cloud zones are beta only, so the default
is beta; move to v1.0 when Microsoft promotes the API. An environment is detached with the version it
was attached with, so changing this detaches nothing.
DESC
  type        = string
  default     = "beta"
  nullable    = false

  validation {
    condition     = contains(["beta", "v1.0"], var.api_version)
    error_message = "api_version must be beta or v1.0."
  }
}

variable "ignore_missing_property" {
  description = <<DESC
Whether a property this module sends, and Graph leaves out of what it returns, counts as unchanged.
True, the provider's default, is the safe choice while the API is in beta. False shows a change on
every plan if Graph drops something it was sent.
DESC
  type        = bool
  default     = true
  nullable    = false
}

variable "retry_error_message_regex" {
  description = <<DESC
Regular expressions for answers from Graph to retry on, beyond the errors the provider always retries
(408, 429 and 5xx). Null or an empty list retries only those. The provider tests them against every answer,
one that worked included, with its address and body, so match the words of one error. A 404 cannot be one: it is
how Graph says that a zone or an environment is gone. They are used for reading the lists back and for detaching an
environment, which keeps the ones it was attached with, and never to make, change or attach anything again.
DESC
  type        = list(string)
  default     = null

  validation {
    # regexall fails on a null and on something that is not a regular expression. (?m) because the text holds
    # several answers, and ^ has to match where each of them starts.
    condition = alltrue([
      for expression in coalesce(var.retry_error_message_regex, []) : try(length(regexall("(?m)${expression}", local.answers_not_to_retry)) == 0, false)
    ])
    error_message = "One of retry_error_message_regex is not a regular expression, or also matches an answer that worked or a 404, which is how Graph says that a zone or an environment is gone. The provider would then send that call again until its timeout. Match the words of one error, such as \"temporarily unavailable\"."
  }
}

variable "timeouts" {
  description = <<DESC
Timeouts for each call's create, read, update and delete, as Go durations such as 5m. Unset keys use
the provider's defaults. An environment keeps the values it was attached with. A plan reads each zone with
the read timeout of the last apply: if that proves too short, set a longer one and run
terraform apply -refresh=false once.
DESC
  type = object({
    create = optional(string)
    delete = optional(string)
    read   = optional(string)
    update = optional(string)
  })
  default  = {}
  nullable = false
}

variable "zones" {
  description = <<DESC
The Defender for Cloud zones to make, keyed by a stable name of your choosing. The key keeps a zone's
place in state: renaming it deletes the zone and makes another, with a new id. To rename a zone,
change display_name.

- display_name: the zone's name in the portal, up to 1,024 characters. Graph takes only A to Z, a to z,
  0 to 9, spaces, hyphens and underscores in it. Default the key.
- description: up to 255 characters. Graph keeps the old text when it is sent an empty one, so this
  cannot be blank, and taking it out goes back to the default, "Managed by Terraform".
- environments: what is in the zone, up to 1,000 entries, keyed by a stable name of your choosing.
  One environment may be in several zones, and once in each. Renaming a key detaches the environment
  and attaches it again. Every entry needs a kind and an id:
  - kind: azureSubscription, awsOrganization, awsAccount, gcpOrganization, gcpProject,
    dockersHubOrganization, devOpsConnection, azureDevOpsOrganization, gitHubOrganization,
    gitLabGroup or jFrogArtifactory.
  - id: for an Azure subscription its GUID, alone or as /subscriptions/<GUID>. For any other kind the
    id its own platform gives it: an AWS account's number, or a GCP project's number and not its name.
    It may come from a resource made in the same run. It may be sensitive, but only the plan that adds the
    environment hides it, and every run after that prints it. Mark the id and not the zone or the map around
    it, which Terraform needs for its keys.
DESC
  type = map(object({
    display_name = optional(string)
    description  = optional(string, "Managed by Terraform")
    environments = optional(map(object({
      kind = optional(string)
      id   = optional(string)
    })), {})
  }))
  default  = {}
  nullable = false
}
