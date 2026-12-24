# A configuration that calls the module with the two ids a test cannot give it directly: one that is
# made in the same run, so that nobody knows it at plan, and one that is sensitive, which Terraform
# would not let out through the module's own outputs if the module were the root. terraform_data stands
# in for whatever makes the subscription: its output is unknown until it is applied.
terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  # Named here although only the module uses it. A test's mock_provider is matched by this source, and
  # without it Terraform runs the real provider, signed in as whoever is at the keyboard.
  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}

variable "subscription_id" {
  description = "The id the subscription turns out to have."
  type        = string
}

variable "account_id" {
  description = "The id of an AWS account, which nobody is to see."
  type        = string
  sensitive   = true
}

resource "terraform_data" "subscription" {
  input = var.subscription_id
}

module "zones" {
  source = "../.."

  zones = {
    production = {
      environments = {
        new      = { kind = "azureSubscription", id = terraform_data.subscription.output }
        payments = { kind = "awsAccount", id = var.account_id }
        data     = { kind = "gcpProject", id = "69483221284" }
      }
    }
  }
}

output "zones" {
  description = "The zones, as the module reports them."
  value       = module.zones.zones
  sensitive   = true
}

output "hidden" {
  description = "Which of the ids in the zones output are sensitive."
  value       = { for name, e in module.zones.zones["production"].environments : name => issensitive(e.id) }
}

output "kinds" {
  description = "The kind of each environment, which the plan knows whatever it knows of the ids."
  value       = { for name, e in module.zones.zones["production"].environments : name => e.kind }
}
