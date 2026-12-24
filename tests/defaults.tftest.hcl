# Tests with a mocked msgraph provider: no cloud, no credentials. They pin what the module sends, what
# the plan refuses and in which words, and what it warns about in the configuration itself. What it finds
# in the tenant is in tenant.tftest.hcl, and what waits for what is in order.tftest.hcl.

mock_provider "msgraph" {}

run "nothing_without_zones" {
  command = plan

  variables {
    zones = null
  }

  assert {
    condition     = length(msgraph_resource.zone) + length(terraform_data.environment) + length(msgraph_resource_action.attach) + length(msgraph_resource_action.detach) == 0
    error_message = "With no zones, nothing should be made."
  }

  assert {
    condition     = length(data.msgraph_resource.environments) + length(data.msgraph_resource.zones_before) + length(data.msgraph_resource.zones_after) == 0
    error_message = "With no zones, nothing should be read."
  }

  assert {
    condition     = length(output.history) + length(output.ids) + length(output.zones) == 0
    error_message = "With no zones, the outputs should be empty."
  }
}

run "what_is_sent" {
  command = apply

  variables {
    zones = {
      production = {
        display_name = "LDO Production"
        description  = "Everything that serves customers."
        environments = {
          platform = { kind = "azureSubscription", id = "02687862-A843-4846-81F0-EFE9EF244DAA" }
          landing  = { kind = "azureSubscription", id = "/subscriptions/18d1c06d-520b-46d1-b309-be218fbc811e" }
          payments = { kind = "awsAccount", id = "181994123251" }
          code     = { kind = "gitLabGroup", id = "LDO platform+tools 100%" }
        }
      }
      development = {}
    }
  }

  override_data {
    target = data.msgraph_resource.environments["production"]
    values = {
      output = {
        environments = [
          { id = "LDO platform+tools 100%", kind = "gitLabGroup" },
          { id = "181994123251", kind = "awsAccount" },
          { id = "/subscriptions/18D1C06D-520B-46D1-B309-BE218FBC811E", kind = "azureSubscription" },
          { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" },
        ]
      }
    }
  }

  override_data {
    target = data.msgraph_resource.zones_after[0]
    values = { output = { zones = [{ id = "05cfec937c214892a14448562ef4bf4a", display_name = "ldo production" }] } }
  }

  override_resource {
    target = msgraph_resource.zone["production"]
    values = {
      id           = "05cfec937c214892a14448562ef4bf4a"
      resource_url = "security/zones/05cfec937c214892a14448562ef4bf4a"
    }
  }

  assert {
    condition = { for zone, r in msgraph_resource.zone : zone => r.body } == {
      development = { description = "Managed by Terraform", displayName = "development" }
      production  = { description = "Everything that serves customers.", displayName = "LDO Production" }
    }
    error_message = "A zone should send its name, or its key, and its description, or the default one, and nothing else."
  }

  assert {
    condition     = alltrue([for r in values(msgraph_resource.zone) : r.url == "security/zones" && r.api_version == "beta" && r.update_method == "PATCH" && r.ignore_missing_property])
    error_message = "A zone should be made in security/zones on Graph beta, and changed with PATCH."
  }

  assert {
    condition = { for key, a in msgraph_resource_action.attach : key => a.body } == {
      "production/code"     = { id = "LDO platform+tools 100%", kind = "gitLabGroup" }
      "production/landing"  = { id = "/subscriptions/18d1c06d-520b-46d1-b309-be218fbc811e", kind = "azureSubscription" }
      "production/payments" = { id = "181994123251", kind = "awsAccount" }
      "production/platform" = { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" }
    }
    error_message = "Attaching should send the id and the kind, and a subscription's id as a path in lower case."
  }

  assert {
    condition     = alltrue([for a in values(msgraph_resource_action.attach) : a.resource_url == msgraph_resource.zone["production"].resource_url && a.action == "environments" && a.method == "POST" && a.when == "apply" && a.api_version == "beta"])
    error_message = "Attaching should be a POST to the zone's environments, when applied."
  }

  assert {
    condition = { for key, d in msgraph_resource_action.detach : key => d.action } == {
      "production/code"     = "environments/LDO%20platform%2Btools%20100%25"
      "production/landing"  = "environments/18d1c06d-520b-46d1-b309-be218fbc811e"
      "production/payments" = "environments/181994123251"
      "production/platform" = "environments/02687862-a843-4846-81f0-efe9ef244daa"
    }
    error_message = "Detaching should address a subscription by its bare GUID, and anything else by its encoded id."
  }

  # A change of either has to replace both actions.
  assert {
    condition     = { for key, e in terraform_data.environment : key => e.input } == { for key, a in msgraph_resource_action.attach : key => sha256("${a.body.kind} ${a.body.id}") }
    error_message = "What is recorded of an environment should be the id and the kind that were sent."
  }

  assert {
    condition     = alltrue([for d in values(msgraph_resource_action.detach) : d.resource_url == msgraph_resource.zone["production"].resource_url && d.method == "DELETE" && d.when == "destroy" && d.api_version == "beta" && d.body == null])
    error_message = "Detaching should be a DELETE with no body, only on destroy."
  }

  assert {
    condition     = data.msgraph_resource.environments["production"].url == "security/zones/05cfec937c214892a14448562ef4bf4a/environments"
    error_message = "Each zone's environments should be read back from the zone's own address."
  }

  assert {
    condition     = data.msgraph_resource.zones_before[*].url == ["security/zones"] && data.msgraph_resource.zones_after[*].url == ["security/zones"]
    error_message = "The list of zones should be read once before anything changes and once afterwards."
  }

  assert {
    condition     = data.msgraph_resource.environments["production"].response_export_values.environments == "value[].{id: id, kind: kind}"
    error_message = "A zone's environments should be read back with their ids and their kinds."
  }

  assert {
    condition     = data.msgraph_resource.zones_before[0].response_export_values.zones == "value[].{id: id, display_name: displayName}"
    error_message = "The list should be read for each zone's id and name before anything changes."
  }

  assert {
    condition     = data.msgraph_resource.zones_after[0].response_export_values.zones == "value[].{id: id, display_name: displayName, created_at: created.dateTime, created_by: created.by, modified_at: modified.dateTime, modified_by: modified.by}"
    error_message = "The list should be read for each zone's id, name and history once everything is attached."
  }

  assert {
    condition     = keys(local.held_by_id.apply) == ["production"] && length(local.differences.apply) == 0
    error_message = "The same environments in another order and another case are compared, and are not a difference."
  }

  assert {
    condition     = keys(output.history) == ["development", "production"] && keys(output.ids) == ["development", "production"] && keys(output.zones) == ["development", "production"]
    error_message = "Every output should have every zone, and the one with nothing in it too."
  }
}

run "nulls_are_defaults" {
  command = apply

  variables {
    api_version               = null
    ignore_missing_property   = null
    retry_error_message_regex = null
    timeouts                  = null
    zones = {
      production = { display_name = null, description = null, environments = null }
    }
  }

  assert {
    condition     = msgraph_resource.zone["production"].body == { description = "Managed by Terraform", displayName = "production" } && msgraph_resource.zone["production"].ignore_missing_property && msgraph_resource.zone["production"].api_version == "beta"
    error_message = "A setting given as null should count as not given."
  }

  assert {
    condition     = alltrue([for t in values(msgraph_resource.zone["production"].timeouts) : t == null]) && data.msgraph_resource.zones_before[0].retry == null
    error_message = "With no timeouts and no retry given, the provider's own should hold."
  }

  assert {
    condition     = length(msgraph_resource_action.attach) == 0
    error_message = "A zone with no environments should attach nothing."
  }
}

run "settings_reach_every_resource" {
  command = apply

  variables {
    api_version               = "v1.0"
    ignore_missing_property   = false
    retry_error_message_regex = ["ScopeBusy", "temporarily unavailable"]
    timeouts                  = { create = "11m", delete = "12m", read = "13m", update = "14m" }
    zones = {
      production = { environments = { payments = { kind = "awsAccount", id = "181994123251" } } }
    }
  }

  assert {
    condition = alltrue([
      for r in [msgraph_resource.zone["production"], msgraph_resource_action.attach["production/payments"], msgraph_resource_action.detach["production/payments"], data.msgraph_resource.environments["production"], data.msgraph_resource.zones_before[0], data.msgraph_resource.zones_after[0]] :
      r.api_version == "v1.0"
    ])
    error_message = "api_version should reach the zone, both actions and every read."
  }

  assert {
    condition = alltrue([
      for r in [msgraph_resource_action.detach["production/payments"], data.msgraph_resource.environments["production"], data.msgraph_resource.zones_before[0], data.msgraph_resource.zones_after[0]] :
      r.retry.error_message_regex == tolist(["ScopeBusy", "temporarily unavailable"])
    ])
    error_message = "The retry should reach the detach and every read."
  }

  # Each sends a POST, and the provider can take an answer that worked for one to retry.
  assert {
    condition     = msgraph_resource.zone["production"].retry == null && msgraph_resource_action.attach["production/payments"].retry == null
    error_message = "The zone and the attach should have no retry."
  }

  assert {
    condition     = msgraph_resource.zone["production"].timeouts == { create = "11m", delete = "12m", read = "13m", update = "14m" } && !msgraph_resource.zone["production"].ignore_missing_property
    error_message = "The zone should have all four timeouts, and ignore_missing_property."
  }

  assert {
    condition = alltrue([
      for a in [msgraph_resource_action.attach["production/payments"], msgraph_resource_action.detach["production/payments"]] :
      a.timeouts.create == "11m" && a.timeouts.delete == "12m"
    ])
    error_message = "The actions should have the create and delete timeouts."
  }

  assert {
    condition     = alltrue([for d in [data.msgraph_resource.environments["production"], data.msgraph_resource.zones_before[0], data.msgraph_resource.zones_after[0]] : d.timeouts.read == "13m"])
    error_message = "Every read should have the read timeout."
  }

  # Each call that is given the retry, what the provider's text holds for any answer, the 404s, and the names in a body.
  # Every line starts at its beginning, or ^ would not match there.
  assert {
    condition = split("\n", trimspace(local.answers_not_to_retry)) == tolist([
      "GET https://graph.microsoft.com/v1.0/security/zones",
      "GET https://graph.microsoft.com/v1.0/security/zones/05cfec937c214892a14448562ef4bf4a/environments",
      "DELETE https://graph.microsoft.com/v1.0/security/zones/05cfec937c214892a14448562ef4bf4a/environments/02687862-a843-4846-81f0-efe9ef244daa",
      "RESPONSE 200: 200 OK",
      "RESPONSE 204: 204 No Content",
      "ERROR CODE UNAVAILABLE",
      "Response contained no body",
      "RESPONSE 404: 404 Not Found",
      "ERROR CODE: UnknownError",
      "{ \"error\": { \"code\": \"UnknownError\", \"message\": \"{\\\"title\\\":\\\"Error occurred.\\\",\\\"status\\\":404,\\\"detail\\\":\\\"CosmosBasedCloudScopesStoreDBClient.GetScopeAsync - 6db665e6-8294-47ee-ab0e-2036403cd730: CloudScope not found. TenantId: 6db665e6-8294-47ee-ab0e-2036403cd730, ScopeId: 05cfec937c214892a14448562ef4bf4a\\\"}\", \"innerError\": { \"date\": \"\", \"request-id\": \"\", \"client-request-id\": \"\" } } }",
      "{ \"error\": { \"code\": \"UnknownError\", \"message\": \"{\\\"title\\\":\\\"Error occurred.\\\",\\\"status\\\":404,\\\"detail\\\":\\\"Environment '/subscriptions/02687862-a843-4846-81f0-efe9ef244daa' not found in scope '05cfec937c214892a14448562ef4bf4a'\\\"}\", \"innerError\": { \"date\": \"\", \"request-id\": \"\", \"client-request-id\": \"\" } } }",
      "@odata.context @odata.nextLink @odata.type aggregations by count created dateTime description displayName id kind modified value ${join(" ", local.environment_kinds)}",
    ])
    error_message = "retry_error_message_regex should be checked against every answer that worked, and against the 404s."
  }
}

# The provider refuses an empty list, with an error that does not name the input.
run "no_retry_expressions_means_none" {
  command = plan

  variables {
    retry_error_message_regex = []
    zones                     = { staging = { environments = { payments = { kind = "awsAccount", id = "181994123251" } } } }
  }

  assert {
    condition     = alltrue([for r in [msgraph_resource_action.detach["staging/payments"], data.msgraph_resource.environments["staging"], data.msgraph_resource.zones_before[0], data.msgraph_resource.zones_after[0]] : r.retry == null])
    error_message = "An empty list should count as one that was not given."
  }
}

# ---- ids that Terraform treats apart ---------------------------------------------------------------
run "unknown_and_sensitive_ids" {
  command = apply

  module {
    source = "./tests/unknown-and-sensitive-ids"
  }

  variables {
    subscription_id = "02687862-A843-4846-81F0-EFE9EF244DAA"
    account_id      = "181994123251"
  }

  assert {
    condition = nonsensitive(jsonencode(output.zones["production"].environments)) == jsonencode({
      data     = { id = "69483221284", kind = "gcpProject" }
      new      = { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" }
      payments = { id = "181994123251", kind = "awsAccount" }
    })
    error_message = "A zone should plan with an id nobody knows yet and one nobody may see, and send both."
  }

  assert {
    condition     = output.hidden == { data = false, new = false, payments = true }
    error_message = "A sensitive id should stay sensitive, and make no other so."
  }
}

# Terraform hides a message that is made from a sensitive value. These hold keys and fixed text, and have to
# be seen.
run "names_what_is_wrong_with_a_sensitive_value" {
  command = plan

  variables {
    zones = {
      nothing = null
      blank   = { display_name = sensitive(" "), description = sensitive("") }
      long    = { display_name = sensitive(format("%01025d", 0)), description = sensitive(format("%0256d", 0)) }
      odd     = { display_name = sensitive("Café") }
      one     = { display_name = sensitive("Shared") }
      two     = { display_name = sensitive("shared ") }
      production = {
        environments = {
          by_name    = { kind = "azureSubscription", id = sensitive("LDO Production") }
          code       = { kind = "gitHubOrganization", id = sensitive("libre-devops") }
          code_again = { kind = "gitHubOrganization", id = sensitive("Libre-DevOps") }
          group      = { kind = "gitLabGroup", id = sensitive("libre-devops/platform") }
          payments   = { kind = sensitive("awsAccount"), id = sensitive("ldo-payments") }
        }
      }
    }
  }

  expect_failures = [
    check.ids_are_numbers,
    check.ids_can_be_detached,
    check.names_unique,
    terraform_data.guard,
    terraform_data.zone["blank"],
    terraform_data.zone["long"],
    terraform_data.zone["odd"],
    terraform_data.zone["production"],
    terraform_data.environment["production/by_name"],
  ]

  assert {
    condition     = !anytrue(flatten([issensitive(local.violations), [for z in values(local.zone_problems) : [for message in values(z) : issensitive(message)]], [for e in values(local.environment_problems) : [for message in values(e) : issensitive(message)]], issensitive(local.shared_names), issensitive(local.not_numbers), issensitive(local.hard_to_detach)]))
    error_message = "No message about a sensitive value should be hidden."
  }

  assert {
    condition     = local.shared_names == ["one and two"]
    error_message = "Zones that share a sensitive name should be named."
  }

  assert {
    condition     = local.not_numbers == ["production/payments"] && local.hard_to_detach == ["production/group: its id holds a slash, which Graph does not take in an address even when it is encoded"]
    error_message = "What is wrong with a sensitive id should be found all the same."
  }
}

# ---- what the plan refuses -------------------------------------------------------------------------
# Every problem in one plan, each on its own zone or environment, in the words a caller reads.
run "refuses_bad_zones" {
  command = plan

  variables {
    zones = {
      nothing  = null
      ""       = null
      blank    = { display_name = "", description = "" }
      spaces   = { display_name = " ", description = " " }
      " "      = {}
      too_long = { display_name = replace(format("%1025s", ""), " ", "x"), description = replace(format("%256s", ""), " ", "x") }
      too_many = { environments = { for i in range(1001) : i => { kind = "awsAccount", id = tostring(100000000000 + i) } } }

      # What Graph refuses in a name. A key counts only where it is the name.
      accent        = { display_name = "Café" }
      brackets      = { display_name = "Payments (UK)" }
      "payments.uk" = {}
      # So no message may say to use this key as it is.
      "null.uk"  = null
      "blank.uk" = { display_name = " " }

      # And what it takes, so these have to stay out of the list below.
      "finance.uk" = { display_name = "Finance_UK - 2" }
      spaces_in_it = { display_name = " LDO  Production\t\u00a01 " }

      # At every limit and over none, so it has to stay out of the list below.
      full = {
        display_name = replace(format("%1024s", ""), " ", "x")
        description  = replace(format("%255s", ""), " ", "x")
        environments = { for i in range(1000) : i => { kind = "awsAccount", id = tostring(100000000000 + i) } }
      }
    }
  }

  expect_failures = [terraform_data.guard, terraform_data.zone["blank"], terraform_data.zone["spaces"], terraform_data.zone[" "], terraform_data.zone["too_long"], terraform_data.zone["too_many"], terraform_data.zone["accent"], terraform_data.zone["brackets"], terraform_data.zone["payments.uk"], terraform_data.zone["blank.uk"]]

  assert {
    condition     = local.violations == tolist(["zone \"\": nothing is given. Give the zone a display_name", "zone \"nothing\": nothing is given. Write {} for a zone that needs no settings", "zone \"null.uk\": nothing is given. Give the zone a display_name"])
    error_message = "A zone with nothing in it should be reported, with what the next plan takes."
  }

  assert {
    condition = { for zone, problems in local.zone_problems : zone => join(" ", compact(values(problems))) } == {
      blank    = "zone \"blank\": description is blank, and Graph would keep the old one. Give some text, or leave description out. zone \"blank\": display_name is blank. Give the zone a name, or leave display_name out to use the key."
      spaces   = "zone \"spaces\": description is blank, and Graph would keep the old one. Give some text, or leave description out. zone \"spaces\": display_name is blank. Give the zone a name, or leave display_name out to use the key."
      " "      = "zone \" \": display_name is blank. Give the zone a name."
      too_long = "zone \"too_long\": description is over 255 characters. Shorten it. zone \"too_long\": display_name is over 1024 characters. Shorten it."
      too_many = "zone \"too_many\": 1001 environments are given. A zone holds up to 1000."
      full     = ""

      accent        = "zone \"accent\": display_name has a character that Graph refuses. Use only A to Z, a to z, 0 to 9, spaces, hyphens and underscores."
      brackets      = "zone \"brackets\": display_name has a character that Graph refuses. Use only A to Z, a to z, 0 to 9, spaces, hyphens and underscores."
      "payments.uk" = "zone \"payments.uk\": its key is its name too, and has a character that Graph refuses. Give the zone a display_name with only A to Z, a to z, 0 to 9, spaces, hyphens and underscores."
      "blank.uk"    = "zone \"blank.uk\": display_name is blank. Give the zone a name."
      "finance.uk"  = ""
      spaces_in_it  = ""
    }
    error_message = "Each problem with a zone should be reported, by zone and setting, with what to write."
  }
}

run "refuses_too_many_zones" {
  command = plan

  variables {
    zones = { for i in range(1001) : "zone-${i}" => {} }
  }

  expect_failures = [terraform_data.guard]

  assert {
    condition     = local.violations == tolist(["1001 zones are given. A tenant holds up to 1000"])
    error_message = "More zones than a tenant holds should be refused."
  }
}

run "accepts_a_full_tenant" {
  command = plan

  variables {
    # One blank name, so that the plan stops at the checks and does not go on to plan a thousand zones.
    zones = { for i in range(1000) : "zone-${i}" => i == 7 ? { display_name = "" } : { display_name = "Zone ${i}" } }
  }

  expect_failures = [terraform_data.zone["zone-7"]]

  assert {
    condition     = length(local.violations) == 0
    error_message = "A thousand zones should be accepted."
  }
}

run "refuses_bad_environments" {
  command = plan

  variables {
    zones = {
      production = {
        environments = {
          nothing   = null
          no_kind   = { id = "181994123251" }
          null_kind = { kind = null, id = "181994123252" }
          case      = { kind = "AwsAccount", id = "326438728454" }
          future    = { kind = "unknownFutureValue", id = "anything" }
          no_id     = { kind = "azureSubscription" }
          null_id   = { kind = "awsAccount", id = null }
          blank     = { kind = "awsAccount", id = " " }
          by_name   = { kind = "azureSubscription", id = "LDO Production" }
          group     = { kind = "azureSubscription", id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa/resourceGroups/rg-ldo-uks-prd-001" }
          bare      = { kind = "azureSubscription", id = "18D1C06D-520B-46D1-B309-BE218FBC811E" }
          path      = { kind = "azureSubscription", id = "/subscriptions/18d1c06d-520b-46d1-b309-be218fbc811e" }

          # One id for two things, which is allowed.
          code   = { kind = "gitHubOrganization", id = "libre-devops" }
          boards = { kind = "azureDevOpsOrganization", id = "Libre-DevOps" }
        }
      }
      twice = { environments = { code = { kind = "gitHubOrganization", id = "libre-devops" }, code_again = { kind = "gitHubOrganization", id = "Libre-DevOps" } } }
      # Three blank ids are three blank ids. They are not the same environment twice, or one id under two kinds.
      development = { environments = { one = { kind = "awsAccount", id = " " }, two = { kind = "awsAccount", id = " " }, three = { kind = "gcpProject", id = " " } } }
      # An environment may be in more than one zone.
      staging = { environments = { bare = { kind = "azureSubscription", id = "18d1c06d-520b-46d1-b309-be218fbc811e" } } }

      "a/b" = { display_name = "LDO A", environments = { c = { kind = "awsAccount", id = "181994123251" } } }
      a     = { environments = { "b/c" = { kind = "awsAccount", id = "326438728454" } } }
    }
  }

  expect_failures = [
    check.ids_can_be_detached,
    terraform_data.guard,
    terraform_data.zone["production"],
    terraform_data.zone["twice"],
    terraform_data.environment["development/one"],
    terraform_data.environment["development/three"],
    terraform_data.environment["development/two"],
    terraform_data.environment["production/blank"],
    terraform_data.environment["production/by_name"],
    terraform_data.environment["production/case"],
    terraform_data.environment["production/future"],
    terraform_data.environment["production/group"],
    terraform_data.environment["production/no_id"],
    terraform_data.environment["production/no_kind"],
    terraform_data.environment["production/nothing"],
    terraform_data.environment["production/null_id"],
    terraform_data.environment["production/null_kind"],
  ]

  assert {
    condition     = local.violations == tolist(["zone \"a\", environment \"b/c\" and zone \"a/b\", environment \"c\" would both be \"a/b/c\" in state. Take the slash out of one of the keys"])
    error_message = "Two environments with one key in state should be reported."
  }

  assert {
    condition = { for key, problems in local.environment_problems : key => problems.kind if problems.kind != "" } == {
      "production/case"      = "zone \"production\", environment \"case\": kind is not one Graph takes. Use one of ${join(", ", local.environment_kinds)}."
      "production/future"    = "zone \"production\", environment \"future\": kind is not one Graph takes. Use one of ${join(", ", local.environment_kinds)}."
      "production/no_kind"   = "zone \"production\", environment \"no_kind\": kind is missing. Use one of ${join(", ", local.environment_kinds)}."
      "production/nothing"   = "zone \"production\", environment \"nothing\": kind is missing. Use one of ${join(", ", local.environment_kinds)}."
      "production/null_kind" = "zone \"production\", environment \"null_kind\": kind is missing. Use one of ${join(", ", local.environment_kinds)}."
    }
    error_message = "Each problem with a kind should be reported, by zone and environment, with what to write."
  }

  assert {
    condition = { for key, problems in local.environment_problems : key => problems.id if problems.id != "" } == {
      "development/one"    = "zone \"development\", environment \"one\": id is missing. Give the id the environment has on its own platform."
      "development/three"  = "zone \"development\", environment \"three\": id is missing. Give the id the environment has on its own platform."
      "development/two"    = "zone \"development\", environment \"two\": id is missing. Give the id the environment has on its own platform."
      "production/blank"   = "zone \"production\", environment \"blank\": id is missing. Give the id the environment has on its own platform."
      "production/by_name" = "zone \"production\", environment \"by_name\": id is not an Azure subscription's. Give its GUID, alone or as /subscriptions/<GUID>."
      "production/group"   = "zone \"production\", environment \"group\": id is not an Azure subscription's. Give its GUID, alone or as /subscriptions/<GUID>."
      "production/no_id"   = "zone \"production\", environment \"no_id\": id is missing. Give the subscription's GUID."
      "production/nothing" = "zone \"production\", environment \"nothing\": id is missing. Give the id the environment has on its own platform."
      "production/null_id" = "zone \"production\", environment \"null_id\": id is missing. Give the id the environment has on its own platform."
    }
    error_message = "Each problem with an id should be reported, by zone and environment, with what to write."
  }

  assert {
    condition = { for zone, problems in local.zone_problems : zone => problems.environments if problems.environments != "" } == {
      production = "zone \"production\": \"bare\" and \"path\" are the same environment. Keep one."
      twice      = "zone \"twice\": \"code\" and \"code_again\" are the same environment. Keep one."
    }
    error_message = "The same kind and id twice in one zone should be reported, and nothing else."
  }

  assert {
    condition     = local.hard_to_detach == ["production/boards and production/code have the same id, and the address of an environment does not give its kind"]
    error_message = "One id under two kinds should be a warning, and neither a missing id nor one kind twice should be."
  }
}

# Whoever does what a message above says should not be refused again.
run "accepts_what_the_messages_say_to_write" {
  command = plan

  variables {
    zones = {
      # "Give the zone a display_name", and "Write {} for a zone that needs no settings".
      ""      = { display_name = "LDO" }
      nothing = {}
      # "Give the zone a name" and "Give some text", or "leave" either out.
      " "   = { display_name = "LDO Production", description = "Some text." }
      blank = {}
      # "Give the zone a display_name with" what Graph takes, and "Take the slash out of one of the keys".
      "a/b" = { display_name = "LDO A-B_1", environments = { c = { kind = "awsAccount", id = "181994123251" } } }
      a     = { environments = { "b-c" = { kind = "awsAccount", id = "326438728454" } } }
      # "Use one of" the kinds, "Give the subscription's GUID", or its path, or the id the environment has elsewhere.
      staging = {
        environments = merge(
          { for i, kind in ["awsAccount", "awsOrganization", "azureDevOpsOrganization", "devOpsConnection", "dockersHubOrganization", "gcpOrganization", "gcpProject", "gitHubOrganization", "gitLabGroup", "jFrogArtifactory"] : kind => { kind = kind, id = tostring(100000000000 + i) } },
          {
            guid = { kind = "azureSubscription", id = "18D1C06D-520B-46D1-B309-BE218FBC811E" }
            path = { kind = "azureSubscription", id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa" }
          },
        )
      }
    }
  }

  assert {
    condition     = length(local.violations) == 0 && toset([for e in local.environments : e.kind]) == toset(local.environment_kinds)
    error_message = "Nothing should be refused, with every kind that the messages offer."
  }
}

run "refuses_another_api_version" {
  command = plan

  variables {
    api_version = "1.0"
  }

  expect_failures = [var.api_version]
}

# The provider tests these against answers that worked too, and would send every call again.
run "refuses_a_retry_on_an_answer_that_worked" {
  command = plan

  variables {
    retry_error_message_regex = ["temporarily unavailable", "(?i)unavailable"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_on_the_start_of_a_read" {
  command = plan

  variables {
    retry_error_message_regex = ["^GET"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_on_the_start_of_a_detach" {
  command = plan

  # The detach is not the first answer in the text, so this one also needs ^ to match at every line.
  variables {
    retry_error_message_regex = ["^DELETE"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# The provider looks at the body too, and an error often names a property.
run "refuses_a_retry_on_the_name_of_a_property" {
  command = plan

  variables {
    retry_error_message_regex = ["temporarily unavailable", "modified"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_on_a_kind" {
  command = plan

  variables {
    retry_error_message_regex = ["(?i)subscription"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# A 404 is how Graph says that a zone or an environment is gone, and an environment keeps the retry it was attached with.
run "refuses_a_retry_on_a_404" {
  command = plan

  variables {
    retry_error_message_regex = ["(?i)not found"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# This is all that a detach says of an environment that is not attached. Nothing else in the list has these words.
run "refuses_a_retry_on_what_a_detach_says" {
  command = plan

  variables {
    retry_error_message_regex = ["Environment '[^']+' not found"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_that_is_null" {
  command = plan

  variables {
    retry_error_message_regex = [null]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_that_is_not_an_expression" {
  command = plan

  variables {
    retry_error_message_regex = ["temporarily (unavailable"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# ---- what the plan warns about -------------------------------------------------------------------
run "warns_of_a_shared_name" {
  command = plan

  variables {
    zones = {
      a     = { display_name = "Production" }
      b     = { display_name = "production " }
      other = {}
    }
  }

  expect_failures = [check.names_unique]

  assert {
    condition     = local.shared_names == ["a and b"]
    error_message = "The zones that share a name should be named together, whatever its case, and no others."
  }
}

run "warns_of_an_id_that_is_not_a_number" {
  command = plan

  variables {
    zones = {
      production = {
        environments = {
          aws_name  = { kind = "awsAccount", id = "ldo-payments" }
          aws_short = { kind = "awsAccount", id = "12345678901" }
          aws       = { kind = "awsAccount", id = "012345678901" }
          gcp_name  = { kind = "gcpProject", id = "ldo-data-prd" }
          gcp       = { kind = "gcpProject", id = "69483221284" }
          other     = { kind = "awsOrganization", id = "o-exampleorgid" }
        }
      }
    }
  }

  expect_failures = [check.ids_are_numbers]

  assert {
    condition     = local.not_numbers == ["production/aws_name", "production/aws_short", "production/gcp_name"]
    error_message = "The accounts and projects without a number for an id should be named, and nothing else."
  }
}

run "warns_of_an_id_that_may_not_be_detached" {
  command = plan

  variables {
    zones = {
      production = {
        environments = {
          group    = { kind = "gitLabGroup", id = "libre-devops/platform" }
          images   = { kind = "dockersHubOrganization", id = "libre-devops/images" }
          platform = { kind = "azureSubscription", id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa" }

          project      = { kind = "gcpProject", id = "69483221284" }
          organisation = { kind = "gcpOrganization", id = "69483221284" }
        }
      }
      # The same id in another zone has another address.
      staging = { environments = { organisation = { kind = "gcpOrganization", id = "69483221284" } } }
    }
  }

  expect_failures = [check.ids_can_be_detached]

  assert {
    condition = local.hard_to_detach == [
      "production/group: its id holds a slash, which Graph does not take in an address even when it is encoded",
      "production/images: its id holds a slash, which Graph does not take in an address even when it is encoded",
      "production/organisation and production/project have the same id, and the address of an environment does not give its kind",
    ]
    error_message = "An id with a slash should be named, unless it is a subscription's, and so should one id under two kinds."
  }
}

# ---- outputs -------------------------------------------------------------------------------------
run "outputs" {
  command = apply

  variables {
    zones = {
      reported = {
        display_name = "LDO Production"
        environments = {
          platform = { kind = "azureSubscription", id = "02687862-A843-4846-81F0-EFE9EF244DAA" }
        }
      }
    }
  }

  override_resource {
    target = msgraph_resource.zone
    values = {
      id           = "05cfec937c214892a14448562ef4bf4a"
      resource_url = "security/zones/05cfec937c214892a14448562ef4bf4a"
    }
  }

  override_data {
    target = data.msgraph_resource.environments
    values = {
      output = { environments = [{ id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" }] }
    }
  }

  # Another zone first, so that history has to be found by the zone's id.
  override_data {
    target = data.msgraph_resource.zones_after
    values = {
      output = {
        zones = [
          {
            id           = "c0ffee00c0ffee00c0ffee00c0ffee00"
            display_name = "LDO Staging"
            created_at   = "2026-11-01T09:00:00Z"
            created_by   = "other@example.com"
            modified_at  = "2026-11-02T09:00:00Z"
            modified_by  = "another@example.com"
          },
          {
            id           = "05cfec937c214892a14448562ef4bf4a"
            display_name = "LDO Production"
            created_at   = "2026-12-01T09:00:00.12345Z"
            created_by   = "first@example.com"
            modified_at  = "2026-12-02T09:00:00.1234567Z"
            modified_by  = "second@example.com"
          },
        ]
      }
    }
  }

  assert {
    condition     = output.ids == { reported = "05cfec937c214892a14448562ef4bf4a" }
    error_message = "ids should map each zone's key to the id Graph gave it."
  }

  assert {
    condition = output.zones == {
      reported = {
        display_name = "LDO Production"
        environments = { platform = { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" } }
        id           = "05cfec937c214892a14448562ef4bf4a"
        url          = "security/zones/05cfec937c214892a14448562ef4bf4a"
      }
    }
    error_message = "zones should hold what was sent, and the zone's id and address."
  }

  assert {
    condition = output.history == {
      reported = {
        created_at  = "2026-12-01T09:00:00.12345Z"
        created_by  = "first@example.com"
        modified_at = "2026-12-02T09:00:00.1234567Z"
        modified_by = "second@example.com"
      }
    }
    error_message = "history should hold what Graph has recorded about these zones, and no others."
  }
}
