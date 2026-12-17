plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

# Lab stacks are created and destroyed often to save money; the vault is protected by
# purge protection + soft delete instead. Turn this back on for real environments.
rule "azurerm_resources_missing_prevent_destroy" {
  enabled = false
}
