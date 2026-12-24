# The YAML the examples recommend, applied against a mocked provider: decoded, passed straight into
# the module, and accepted by its checks. No cloud, no credentials.

mock_provider "msgraph" {}

run "minimal_example" {
  command = apply

  module {
    source = "./examples/minimal"
  }

  assert {
    condition = { for key, zone in output.zones : key => { name = zone.display_name, environments = keys(zone.environments) } } == {
      production = { name = "LDO Production", environments = [] }
    }
    error_message = "The minimal example should make the one zone in its file, with nothing in it."
  }
}

run "minimal_example_with_a_subscription" {
  command = apply

  module {
    source = "./examples/minimal"
  }

  variables {
    subscriptions = { platform = "02687862-a843-4846-81f0-efe9ef244daa" }
  }

  assert {
    condition     = output.zones["production"].environments == { platform = { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" } }
    error_message = "The subscriptions input should reach the zone."
  }
}

run "complete_example" {
  command = apply

  module {
    source = "./examples/complete"
  }

  assert {
    condition = { for key, zone in output.zones : key => { name = zone.display_name, environments = keys(zone.environments) } } == {
      payments   = { name = "LDO Payments", environments = [] }
      production = { name = "LDO All Production", environments = [] }
    }
    error_message = "Every file's zone should reach the module, with nothing in any of them."
  }
}

run "complete_example_with_a_subscription" {
  command = apply

  module {
    source = "./examples/complete"
  }

  variables {
    subscriptions = { platform = "02687862-a843-4846-81f0-efe9ef244daa" }
  }

  assert {
    condition     = alltrue([for zone in values(output.zones) : zone.environments == { platform = { id = "/subscriptions/02687862-a843-4846-81f0-efe9ef244daa", kind = "azureSubscription" } }])
    error_message = "Both zones should share the subscription."
  }
}

# Straight from yamldecode, with every key the schema allows and every kind.
run "every_key" {
  command = apply

  variables {
    zones = yamldecode(file("tests/fixtures/valid/every-key.yaml")).zones
  }

  assert {
    condition     = output.zones["everything"].display_name == "Everything connected" && msgraph_resource.zone["everything"].body.description == "One environment of every kind."
    error_message = "A zone's settings should reach the module as the file has them."
  }

  assert {
    condition = { for name, e in output.zones["everything"].environments : name => "${e.kind} ${e.id}" } == {
      all-of-aws   = "awsOrganization o-exampleorgid"
      all-of-gcp   = "gcpOrganization 123456789012"
      artefacts    = "jFrogArtifactory ldo-artefacts"
      boards       = "azureDevOpsOrganization ldo-boards"
      code         = "gitHubOrganization ldo-code"
      data-gcp     = "gcpProject 69483221284"
      images       = "dockersHubOrganization ldo-images"
      landing-zone = "azureSubscription /subscriptions/18d1c06d-520b-46d1-b309-be218fbc811e"
      mirrors      = "gitLabGroup ldo-mirrors"
      payments-aws = "awsAccount 012345678901"
      pipelines    = "devOpsConnection ldo-pipelines"
      platform     = "azureSubscription /subscriptions/02687862-a843-4846-81f0-efe9ef244daa"
    }
    error_message = "Every kind should reach the module with its id, and a quoted number should keep its leading zero."
  }

  assert {
    condition     = toset([for e in values(output.zones["everything"].environments) : e.kind]) == toset(local.environment_kinds)
    error_message = "The file should have one environment of every kind the module takes."
  }

  assert {
    condition     = msgraph_resource.zone["key-only"].body == { description = "Managed by Terraform", displayName = "key-only" }
    error_message = "A zone written as {} should get its key for a name, and the default description."
  }
}

# ---- the schema and the module agree -------------------------------------------------------------
# Every broken file whose mistake is still there once Terraform has decoded it, each as the zone its file
# is named for. The others hold a key Terraform drops, a list where it wants a map, or a number it turns
# into text, which is what the schema is for, or a zone key that is the mistake itself, which this run would
# replace: refuses_bad_zones in defaults.tftest.hcl has those.
run "broken_files" {
  command = plan

  variables {
    zones = merge([
      for name in [
        "description-blank", "description-too-long", "display-name-blank", "display-name-characters", "display-name-too-long", "environment-without-id", "environment-without-kind",
        "environment-without-settings", "id-blank", "kind-unknown", "subscription-by-name", "subscription-resource-group", "zone-without-braces",
      ] : { for zone in values(yamldecode(file("tests/fixtures/broken/${name}.yaml")).zones) : name => zone }
    ]...)
  }

  expect_failures = [
    terraform_data.guard,
    terraform_data.zone["description-blank"],
    terraform_data.zone["description-too-long"],
    terraform_data.zone["display-name-blank"],
    terraform_data.zone["display-name-characters"],
    terraform_data.zone["display-name-too-long"],
    terraform_data.environment["environment-without-id/payments"],
    terraform_data.environment["environment-without-kind/payments"],
    terraform_data.environment["environment-without-settings/payments"],
    terraform_data.environment["id-blank/payments"],
    terraform_data.environment["kind-unknown/payments"],
    terraform_data.environment["subscription-by-name/platform"],
    terraform_data.environment["subscription-resource-group/platform"],
  ]

  assert {
    condition     = local.violations == tolist(["zone \"zone-without-braces\": nothing is given. Write {} for a zone that needs no settings"])
    error_message = "A zone with nothing after its key should be reported: ${jsonencode(local.violations)}"
  }
}

run "schema_has_the_module_s_rules" {
  command = plan

  assert {
    condition     = jsondecode(file("schema/zones.schema.json")).properties.zones.maxProperties == local.zones_max
    error_message = "The schema and the module should allow the same number of zones."
  }

  assert {
    condition = { for key, setting in jsondecode(file("schema/zones.schema.json"))["$defs"].zone.properties : key => try(setting.maxLength, setting.maxProperties) } == {
      description  = local.description_max_length
      display_name = local.display_name_max_length
      environments = local.environments_max
    }
    error_message = "A zone should have the same settings and limits in the schema and the module."
  }

  assert {
    condition     = jsondecode(file("schema/zones.schema.json"))["$defs"].zone.properties.environments.additionalProperties.properties.kind.enum == local.environment_kinds
    error_message = "The schema and the module should take the same kinds."
  }

  assert {
    condition     = jsondecode(file("schema/zones.schema.json"))["$defs"].zone.properties.environments.additionalProperties.then.properties.id.pattern == local.subscription_pattern
    error_message = "The schema and the module should take the same forms of a subscription's id."
  }
}

# A name of each sort, given as a display_name and as the key of a zone without one.
run "schema_takes_the_names_the_module_takes" {
  command = plan

  variables {
    zones = { for name in ["LDO Production", " a-b_C  9 ", "\u00a0LDO\u00a0UK", "-", "Café", "Payments (UK)", "payments.uk", "a/b", " ", ""] : name => {} }
  }

  expect_failures = [
    terraform_data.zone["Café"], terraform_data.zone["Payments (UK)"], terraform_data.zone["payments.uk"], terraform_data.zone["a/b"], terraform_data.zone[" "], terraform_data.zone[""],
  ]

  assert {
    condition = alltrue([
      for pattern in concat([jsondecode(file("schema/zones.schema.json"))["$defs"].zone.properties.display_name.pattern], keys(jsondecode(file("schema/zones.schema.json")).properties.zones.patternProperties)) :
      { for name in keys(var.zones) : name => can(regex(pattern, name)) } == { for name, problems in local.zone_problems : name => problems.display_name == "" }
    ])
    error_message = "The schema should take the names the module takes, as a display_name and as the key of a zone without one."
  }
}
