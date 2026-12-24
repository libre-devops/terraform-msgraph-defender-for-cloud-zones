# check blocks run after every plan and apply and warn, without blocking, about something that needs a
# person's attention. The hard rules are in locals.tf and fail the plan through the preconditions in
# main.tf.

# Someone attached or detached an environment outside Terraform, which the actions cannot see, or made
# another zone with one of these names. Nothing else would say so. The plan looks at the tenant as it
# finds it, and the apply at what it leaves behind. With the second alone, every plan that makes a zone
# would end with a warning that this is not known yet, and that fails a test of a configuration that calls
# this module.
check "tenant_matches" {
  assert {
    condition     = terraform.applying || length(local.differences.plan) == 0
    error_message = "What is in the tenant is not what zones gives:\n  - ${join("\n  - ", local.differences.plan)}"
  }

  assert {
    condition     = !terraform.applying || length(local.differences.apply) == 0
    error_message = "What is in the tenant is not what zones gives:\n  - ${join("\n  - ", local.differences.apply)}"
  }
}

# Advisory only: Graph lets two zones have one name, and a list of zones then shows them alike.
check "names_unique" {
  assert {
    condition     = length(local.shared_names) == 0
    error_message = "These zones share a display name (advisory): ${join(", ", local.shared_names)}."
  }
}

# Advisory only: an AWS account and a GCP project are known by number. A name in its place is an easy
# mistake, and so is a number without quotes in YAML, which loses its leading zeros on the way.
check "ids_are_numbers" {
  assert {
    condition     = length(local.not_numbers) == 0
    error_message = "An awsAccount's id is its 12 digit number and a gcpProject's is its project number, so these look wrong. In YAML, put the number in quotes (advisory): ${join(", ", local.not_numbers)}."
  }
}

# Advisory only: Graph would attach one of these, and may then not find it to detach it, or find the
# other one.
check "ids_can_be_detached" {
  assert {
    condition     = length(local.hard_to_detach) == 0
    error_message = "Graph may attach these, and then fail to detach them or detach the wrong one (advisory):\n  - ${join("\n  - ", local.hard_to_detach)}"
  }
}
