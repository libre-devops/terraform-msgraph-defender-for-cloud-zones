# What the tenant holds against what zones gives. A mocked provider answers for the tenant: somebody has changed
# both zones in the portal, and made another one with a name that is taken. Names are compared without their
# case and the spaces around them, so there is a space around each of these. One zone has no name and another
# no id, and two environments have no kind or no id. Graph is not known to list any of these. One that was read would
# stop every plan, apply and destroy, or end the comparison without a word.

mock_provider "msgraph" {}

variables {
  zones = {
    production = {
      display_name = " LDO Production"
      environments = {
        platform = { kind = "azureSubscription", id = "02687862-a843-4846-81f0-efe9ef244daa" }
        payments = { kind = "awsAccount", id = "181994123251" }
        data     = { kind = "gcpProject", id = "69483221284" }
      }
    }
    # Nothing is given for this one, and Graph holds something all the same.
    emptied = {}
  }
}

override_resource {
  target = msgraph_resource.zone["production"]
  values = { id = "05cfec937c214892a14448562ef4bf4a" }
}

override_resource {
  target = msgraph_resource.zone["emptied"]
  values = { id = "c0ffee00c0ffee00c0ffee00c0ffee00" }
}

override_data {
  target = data.msgraph_resource.environments
  values = {
    output = {
      environments = [
        { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" },
        { id = "326438728454", kind = "awsAccount" },
        { id = "69483221284", kind = "gcpOrganization" },
        { id = "ldo-aks", kind = "unknownFutureValue" },
        { id = "ldo-registry", kind = null },
        { id = null, kind = "awsAccount" },
      ]
    }
  }
}

override_data {
  target = data.msgraph_resource.zones_before
  values = {
    output = {
      zones = [
        { id = "05cfec937c214892a14448562ef4bf4a", display_name = " LDO Production" },
        { id = "8b1d9f0a6a3e4a0c9b7e2f5d4c3b2a19", display_name = "LDO production " },
        { id = "c0ffee00c0ffee00c0ffee00c0ffee00", display_name = "emptied" },
        { id = "f6e190cba2f64bcba703694aedb81712", display_name = "LDO Staging" },
        { id = "3d0e6b1c9f2a4c7d8e5b0a1f2c3d4e5f", display_name = null },
        { id = null, display_name = "LDO Production" },
      ]
    }
  }
}

override_data {
  target = data.msgraph_resource.zones_after
  values = {
    output = {
      zones = [
        { id = "05cfec937c214892a14448562ef4bf4a", display_name = " LDO Production" },
        { id = "8b1d9f0a6a3e4a0c9b7e2f5d4c3b2a19", display_name = "LDO production " },
        { id = "c0ffee00c0ffee00c0ffee00c0ffee00", display_name = "emptied" },
        { id = "f6e190cba2f64bcba703694aedb81712", display_name = "LDO Staging" },
        { id = "3d0e6b1c9f2a4c7d8e5b0a1f2c3d4e5f", display_name = null },
        { id = null, display_name = "LDO Production" },
      ]
    }
  }
}

# Only other people's zones are there so far. Terraform fails a run that plans when a check has to wait for the
# apply, so this one passes only if the plan can decide them all.
run "a_first_plan_decides_every_check" {
  command = plan

  override_data {
    target = data.msgraph_resource.zones_before
    values = { output = { zones = [{ id = "f6e190cba2f64bcba703694aedb81712", display_name = "LDO Staging" }, { id = "3d0e6b1c9f2a4c7d8e5b0a1f2c3d4e5f", display_name = null }] } }
  }

  assert {
    condition     = length(local.differences.plan) == 0
    error_message = "A zone that is not made yet should not be compared, and another with another name should not be named."
  }
}

run "an_apply_warns" {
  command = apply

  expect_failures = [check.tenant_matches]

  assert {
    condition = local.differences.apply == tolist([
      "emptied: awsAccount 326438728454 is attached and is not in the configuration. Detach it in the Defender portal, then add it to zones if it belongs there",
      "emptied: azureSubscription /subscriptions/02687862-a843-4846-81f0-efe9ef244daa is attached and is not in the configuration. Detach it in the Defender portal, then add it to zones if it belongs there",
      "emptied: gcpOrganization 69483221284 is attached and is not in the configuration. Detach it in the Defender portal, then add it to zones if it belongs there",
      "emptied: unknownFutureValue ldo-aks is attached and is not in the configuration. Detach it in the Defender portal. This module cannot attach one of its kind, so if it has to be in a zone, use one that Terraform does not manage",
      "production/data is not attached. To attach it again: terraform apply -replace='module.<name>.msgraph_resource_action.attach[\"production/data\"]'",
      "production/payments is not attached. To attach it again: terraform apply -replace='module.<name>.msgraph_resource_action.attach[\"production/payments\"]'",
      "production: another zone in the tenant has this name, with the id 8b1d9f0a6a3e4a0c9b7e2f5d4c3b2a19. If it is the one to manage, import it as the README shows. If not, give this one another display_name, or rename or delete the other in the Defender portal",
      "production: awsAccount 326438728454 is attached and is not in the configuration. Detach it in the Defender portal, then add it to zones if it belongs there",
      "production: gcpOrganization 69483221284 is attached and is not in the configuration. Detach it in the Defender portal, then add it to zones if it belongs there",
      "production: unknownFutureValue ldo-aks is attached and is not in the configuration. Detach it in the Defender portal. This module cannot attach one of its kind, so if it has to be in a zone, use one that Terraform does not manage",
    ])
    error_message = "What is missing, what is not known and what has the same name should all be named, with what to do."
  }
}

# Nothing is left to change, so the plan reads everything itself. The list it uses is its own.
run "a_plan_warns_as_well" {
  command = plan

  override_data {
    target = data.msgraph_resource.zones_after
    values = { output = { zones = [] } }
  }

  expect_failures = [check.tenant_matches]

  assert {
    condition     = length(local.differences.plan) == 10 && length(local.differences.apply) == 0
    error_message = "A plan should compare the tenant as it finds it."
  }
}

# The list that the plan read can hold a zone that the same apply deletes, for one because its key changed.
run "an_apply_looks_at_what_it_leaves" {
  command = apply

  variables {
    zones = { emptied = {} }
  }

  override_data {
    target = data.msgraph_resource.environments
    values = { output = { environments = [] } }
  }

  override_data {
    target = data.msgraph_resource.zones_before
    values = { output = { zones = [{ id = "8b1d9f0a6a3e4a0c9b7e2f5d4c3b2a19", display_name = "emptied" }] } }
  }

  override_data {
    target = data.msgraph_resource.zones_after
    values = { output = { zones = [{ id = "c0ffee00c0ffee00c0ffee00c0ffee00", display_name = "emptied" }] } }
  }

  assert {
    condition     = length(local.differences.plan) == 1 && length(local.differences.apply) == 0
    error_message = "An apply should warn about what it leaves in the tenant, and not about what its plan found."
  }
}

# A mocked provider can answer every read alike, and then there is no list of environments in the answer.
run "an_answer_without_a_list_is_not_compared" {
  command = apply

  variables {
    zones = { emptied = { environments = { payments = { kind = "awsAccount", id = "181994123251" } } } }
  }

  override_data {
    target = data.msgraph_resource.environments
    values = { output = { zones = [] } }
  }

  assert {
    condition     = length(local.held_by_id.apply) == 0
    error_message = "A zone whose environments were not read should not be compared, as if it held none."
  }
}
