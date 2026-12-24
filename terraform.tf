terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    msgraph = {
      source = "Microsoft/msgraph"
      # 0.6.0 is the first version that can run an action when it is destroyed, which is how this
      # module detaches an environment. CI validates and tests on it.
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}
