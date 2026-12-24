# What can be wrong between entries. Their keys alone decide it, so it is all reported at plan.
resource "terraform_data" "guard" {
  lifecycle {
    precondition {
      condition     = length(local.violations) == 0
      error_message = "${length(local.violations)} problem(s) in zones:\n  - ${join("\n  - ", local.violations)}"
    }
  }
}

# What can be wrong with one zone, and with one environment further down. Each has its own checks,
# because Terraform cannot read a list that holds one value it does not know yet: in a single list, an
# id made in the same run would hide every other mistake until the apply.
resource "terraform_data" "zone" {
  for_each = local.zones

  lifecycle {
    precondition {
      condition     = local.zone_problems[each.key].display_name == ""
      error_message = local.zone_problems[each.key].display_name
    }

    precondition {
      condition     = local.zone_problems[each.key].description == ""
      error_message = local.zone_problems[each.key].description
    }

    precondition {
      condition     = local.zone_problems[each.key].environments == ""
      error_message = local.zone_problems[each.key].environments
    }
  }
}

# The checks on each environment, and what it is, so that a change of kind or id replaces both actions
# below. Neither can be left to change in place:
#
# - Changed in place, an attach that Graph refuses stays in state as the old environment, which has just
#   been detached. Going back to the old id would then look like no change, and attach nothing. So would
#   an id that is not known at plan and turns out to be the same.
# - The address to detach holds the id and not the kind, so a change of kind alone would never detach the
#   old one.
#
# It is kept as a hash, because to Terraform a mark is a change as well: with the id itself here, a caller who
# marks it as sensitive would have the environment detached and attached again.
resource "terraform_data" "environment" {
  for_each = local.attachments

  input = nonsensitive(sha256("${each.value.kind} ${each.value.sent_id}"))

  lifecycle {
    precondition {
      condition     = local.environment_problems[each.key].kind == ""
      error_message = local.environment_problems[each.key].kind
    }

    precondition {
      condition     = local.environment_problems[each.key].id == ""
      error_message = local.environment_problems[each.key].id
    }
  }
}

# The zone itself is a name and a description, and Graph changes both in place. It always gets a
# description: Graph keeps the old one when it is sent an empty one or a null.
#
# Its environments are not sent with it, although Graph takes them. When Defender does not know one of
# them, Graph refuses the call, makes the zone all the same and does not give its id, which leaves a zone
# that is in nobody's state. Attached one by one below, a refused environment does not take the zone or
# the others with it.
#
# It has no retry. The provider tests an expression against answers that worked as well, so one that
# happened to fit the zone's own name would make zone after zone.
resource "msgraph_resource" "zone" {
  for_each = local.zones

  url         = local.collection
  api_version = var.api_version
  body = {
    displayName = local.display_names[each.key]
    description = each.value.description
  }

  update_method           = "PATCH"
  ignore_missing_property = var.ignore_missing_property

  timeouts {
    create = var.timeouts.create
    delete = var.timeouts.delete
    read   = var.timeouts.read
    update = var.timeouts.update
  }

  # Everything below needs the zone, so nothing is made or attached until every check has passed. That
  # goes for a plan with -target as well, which leaves out whatever the target does not depend on.
  depends_on = [terraform_data.guard, terraform_data.zone, terraform_data.environment]
}

# Graph attaches an environment with a POST and detaches it with a DELETE, and changes nothing in
# place. It knows a subscription as /subscriptions/<GUID> but finds it at its bare GUID, where
# msgraph_resource would look for it under the id as it is, slashes and all. So a pair of actions does
# it for every kind: this one attaches. It has no retry, for the same reason as the zone.
resource "msgraph_resource_action" "attach" {
  for_each = local.attachments

  resource_url = msgraph_resource.zone[each.value.zone].resource_url
  action       = "environments"
  method       = "POST"
  api_version  = var.api_version
  when         = "apply"
  body         = { id = each.value.sent_id, kind = each.value.kind }

  timeouts {
    create = var.timeouts.create
    delete = var.timeouts.delete
  }

  lifecycle {
    # Either of these changing would run it again, on an environment that is already attached.
    ignore_changes       = [api_version, timeouts]
    replace_triggered_by = [terraform_data.environment[each.key]]
  }
}

# And this one detaches, when the environment leaves the configuration, its zone goes, or its kind or
# id changes. It does nothing at any other time. It depends on the attach so that Terraform runs every
# detach in an apply before any attach: an environment whose key changed is then detached before it is
# attached again.
#
# Terraform orders whole resources and not their entries, so one attach that Graph refuses also keeps
# the detach of every other new environment out of the state, until an apply succeeds. One that is taken
# out before then stays attached. The other way round, the refused one would have a detach too, for
# something that was never attached: correcting its id, the usual next step, would fail with a 404.
resource "msgraph_resource_action" "detach" {
  for_each = local.attachments

  resource_url = msgraph_resource.zone[each.value.zone].resource_url
  action       = "environments/${each.value.address}"
  method       = "DELETE"
  api_version  = var.api_version
  when         = "destroy"

  retry = length(coalesce(var.retry_error_message_regex, [])) == 0 ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.timeouts.create
    delete = var.timeouts.delete
  }

  lifecycle {
    # A new api_version would replace this, and replacing it detaches the environment. A new retry or
    # timeout would change it in place, which provider 0.6.0 fails at for an action that runs on
    # destroy. So an environment keeps the settings it was attached with.
    ignore_changes       = [api_version, retry, timeouts]
    replace_triggered_by = [terraform_data.environment[each.key]]
  }

  depends_on = [msgraph_resource_action.attach]
}

# The actions do not remember what Graph holds, so each zone's environments are read back for the
# check in checks.tf. Keyed by the zones in state and not by the input: a refresh-only plan has no
# address for a zone that someone deleted. To wait for the detach is to wait for the attach as well, and
# an apply that only detaches then still reads what it leaves behind.
data "msgraph_resource" "environments" {
  for_each = msgraph_resource.zone

  url         = "${each.value.resource_url}/environments"
  api_version = var.api_version

  response_export_values = {
    environments = "value[].{id: id, kind: kind}"
  }

  retry = length(coalesce(var.retry_error_message_regex, [])) == 0 ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    read = var.timeouts.read
  }

  depends_on = [msgraph_resource_action.detach]
}

# Every zone in the tenant, as the plan finds them. Graph makes a second zone with a name that is taken,
# and says nothing, so the check in checks.tf looks for one. This read waits for nothing, so that a plan
# has it whatever else is going to change.
data "msgraph_resource" "zones_before" {
  count = length(local.zones) == 0 ? 0 : 1

  url         = local.collection
  api_version = var.api_version

  response_export_values = {
    zones = "value[].{id: id, display_name: displayName}"
  }

  retry = length(coalesce(var.retry_error_message_regex, [])) == 0 ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    read = var.timeouts.read
  }
}

# And as the apply leaves them, for the same check and for the history output, which says when each zone
# was made and last changed, and by whom. The zone's own resource holds that too, but as it was before the
# environments were attached: if attaching one counts as a change to its zone, the next plan would show
# the output changing.
data "msgraph_resource" "zones_after" {
  count = length(local.zones) == 0 ? 0 : 1

  url         = local.collection
  api_version = var.api_version

  response_export_values = {
    zones = "value[].{id: id, display_name: displayName, created_at: created.dateTime, created_by: created.by, modified_at: modified.dateTime, modified_by: modified.by}"
  }

  retry = length(coalesce(var.retry_error_message_regex, [])) == 0 ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    read = var.timeouts.read
  }

  # The zone is named as well, because a new zone without environments has no attach to wait for. The detach is
  # not: a resource with create_before_destroy hands that setting to everything it reads, and a detach that had it
  # would run after the attach.
  depends_on = [msgraph_resource.zone, msgraph_resource_action.attach]
}
