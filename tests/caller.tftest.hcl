# What the README gives a caller for a test of their own configuration, used here on an example.

mock_provider "msgraph" {}

run "plan" {
  command = plan

  module {
    source = "./examples/minimal"
  }

  assert {
    condition     = output.zones["production"].display_name == "LDO Production"
    error_message = "The zone should have the name in its file."
  }
}

# A subscription that another resource makes in the same run. The plan does not know its id, and has to know the
# rest.
run "plan_with_a_subscription_made_in_the_same_run" {
  command = plan

  module {
    source = "./tests/unknown-and-sensitive-ids"
  }

  variables {
    subscription_id = "02687862-a843-4846-81f0-efe9ef244daa"
    account_id      = "181994123251"
  }

  assert {
    condition     = output.kinds == { data = "gcpProject", new = "azureSubscription", payments = "awsAccount" }
    error_message = "An id that is not known yet should not hide the zone's environments."
  }
}
