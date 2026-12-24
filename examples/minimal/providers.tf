# Signs in as whoever the Azure CLI is signed in as, and that has to be a person: run
# `az login --allow-no-subscriptions --tenant <tenant id>` as an administrator first. Graph refuses an
# application for these calls, so a service principal, a managed identity or a pipeline cannot apply this.
provider "msgraph" {}
