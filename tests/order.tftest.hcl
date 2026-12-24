# What waits for what, and what makes an action run again. -target plans one resource and everything it waits
# for, so whatever is missing from that plan is not waited for.

mock_provider "msgraph" {}

variables {
  payments = { kind = "awsAccount", id = "181994123251" }
}

# One problem between entries, one in a zone and one in an environment, none of them in the zone that is planned.
run "a_zone_waits_for_every_check" {
  command = plan

  plan_options {
    target = [msgraph_resource.zone["production"]]
  }

  variables {
    zones = {
      nothing     = null
      blank       = { display_name = " " }
      development = { environments = { payments = { kind = "awsAccount" } } }
      production  = {}
    }
  }

  expect_failures = [terraform_data.guard, terraform_data.zone["blank"], terraform_data.environment["development/payments"]]
}

# Terraform then runs every detach before any attach, so an environment whose key changed is not lost.
run "a_detach_waits_for_the_attach" {
  command = plan

  plan_options {
    target = [msgraph_resource_action.detach]
  }

  variables {
    zones = { production = { environments = { payments = var.payments } } }
  }

  assert {
    condition     = msgraph_resource_action.attach["production/payments"].method == "POST"
    error_message = "The detach should wait for the attach."
  }
}

run "the_environments_are_read_last" {
  command = plan

  plan_options {
    target = [data.msgraph_resource.environments]
  }

  variables {
    zones = { production = { environments = { payments = var.payments } } }
  }

  assert {
    condition     = msgraph_resource_action.attach["production/payments"].method == "POST" && msgraph_resource_action.detach["production/payments"].method == "DELETE"
    error_message = "The read of the environments should wait for the attach and the detach."
  }
}

run "the_history_is_read_once_they_are_attached" {
  command = plan

  plan_options {
    target = [data.msgraph_resource.zones_after]
  }

  variables {
    zones = { production = { environments = { payments = var.payments } } }
  }

  assert {
    condition     = msgraph_resource_action.attach["production/payments"].method == "POST"
    error_message = "The read of the zones should wait for the attach."
  }
}

# A mocked resource that is only changed keeps its id, and one that is made again gets another, which is how the
# next runs tell the two apart.
run "made" {
  variables {
    zones = {
      production = {
        environments = {
          kept    = var.payments
          moved   = { kind = "awsAccount", id = "326438728454" }
          retyped = { kind = "gcpProject", id = "69483221284" }
        }
      }
    }
  }
}

# Whatever uses a zone's id would otherwise be planned again with every change of what is in the zone.
run "a_change_of_environments_leaves_the_zone_known" {
  command = plan

  variables {
    zones = { production = { environments = { kept = var.payments } } }
  }

  assert {
    condition     = output.ids["production"] == run.made.ids["production"] && output.zones["production"] == merge(run.made.zones["production"], { environments = { kept = var.payments } })
    error_message = "Taking environments out should change nothing else in ids and zones, and the plan should know them."
  }
}

# A resource with create_before_destroy hands that setting to everything it reads, and a detach that had it would
# run after the attach. So nothing that an output reads may wait for the detach. A read that does is put off until
# the apply, and this plan could then not know the history.
run "no_output_waits_for_the_detach" {
  command = plan

  plan_options {
    replace = [msgraph_resource_action.detach["production/kept"]]
  }

  variables {
    zones = {
      production = {
        environments = {
          kept    = var.payments
          moved   = { kind = "awsAccount", id = "326438728454" }
          retyped = { kind = "gcpProject", id = "69483221284" }
        }
      }
    }
  }

  assert {
    condition     = output.history["production"].created_at == null && output.ids == run.made.ids && output.zones == run.made.zones
    error_message = "The plan should know every output while a detach is replaced."
  }
}

run "a_new_id_or_kind_runs_both_actions_again" {
  variables {
    zones = {
      production = {
        environments = {
          kept    = var.payments
          moved   = { kind = "awsAccount", id = "123456789012" }
          retyped = { kind = "gcpOrganization", id = "69483221284" }
        }
      }
    }
  }

  override_resource {
    target = msgraph_resource_action.attach
    values = { id = "made in this run" }
  }

  override_resource {
    target = msgraph_resource_action.detach
    values = { id = "made in this run" }
  }

  assert {
    condition     = { for key, a in msgraph_resource_action.attach : key => a.id == "made in this run" } == { "production/kept" = false, "production/moved" = true, "production/retyped" = true }
    error_message = "A new id or a new kind should attach the environment again, and leave the others alone."
  }

  assert {
    condition     = { for key, d in msgraph_resource_action.detach : key => d.id == "made in this run" } == { "production/kept" = false, "production/moved" = true, "production/retyped" = true }
    error_message = "A new id or a new kind should detach the old environment, and leave the others alone."
  }
}

# What is wrong with the input is only a warning to a refresh-only plan, which goes on to read every argument that is
# made from it. None of that may stop it with an error that points into the module.
run "a_refresh_only_plan_while_the_input_is_half_edited" {
  command = plan

  plan_options {
    mode = refresh-only
  }

  variables {
    zones = {
      added      = { environments = null }
      production = { environments = { kept = { kind = "awsAccount" }, moved = { id = "123456789012" }, retyped = null } }
    }
  }

  assert {
    condition     = length(compact(flatten([for problems in values(local.environment_problems) : values(problems)]))) == 4
    error_message = "The plan should say what is missing."
  }

  assert {
    condition     = output.ids == { added = null, production = run.made.ids["production"] }
    error_message = "The outputs should have the zone that is there."
  }
}

# Attaching again would fail, and detaching would take the environment out of its zone.
run "new_settings_run_neither_action" {
  variables {
    api_version               = "v1.0"
    retry_error_message_regex = ["temporarily unavailable"]
    timeouts                  = { create = "11m", delete = "12m" }
    zones = {
      production = {
        environments = {
          kept    = var.payments
          moved   = { kind = "awsAccount", id = "123456789012" }
          retyped = { kind = "gcpOrganization", id = "69483221284" }
        }
      }
    }
  }

  override_resource {
    target = msgraph_resource_action.attach
    values = { id = "made by new settings" }
  }

  override_resource {
    target = msgraph_resource_action.detach
    values = { id = "made by new settings" }
  }

  assert {
    condition     = alltrue([for a in concat(values(msgraph_resource_action.attach), values(msgraph_resource_action.detach)) : a.id != "made by new settings" && a.api_version == "beta" && a.retry == null && alltrue([for t in values(a.timeouts) : t == null])])
    error_message = "An environment should keep the settings it was attached with."
  }
}
