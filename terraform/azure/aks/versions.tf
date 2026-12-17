terraform {
  required_version = ">= 1.6.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = ">= 4.81, < 5.0"
    }
  }

  # Remote state: create the storage account once (see README), then uncomment and
  # run `terraform init -migrate-state`. Entra ID auth instead of storage keys; the
  # blob lease gives state locking for free.
  # backend "azurerm" {
  #   resource_group_name  = "rg-tfstate"
  #   storage_account_name = "<globally-unique-name>"
  #   container_name       = "tfstate"
  #   key                  = "platform-lab/azure/aks/terraform.tfstate"
  #   use_azuread_auth     = true
  # }
}

provider "azurerm" {
  # Subscription comes from ARM_SUBSCRIPTION_ID (or `az account set`)
  features {}
  storage_use_azuread = true
}
