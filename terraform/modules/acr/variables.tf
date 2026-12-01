variable "name" {
  description = "Globally unique registry name (lowercase letters and numbers only)"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the registry in"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "sku" {
  description = "Registry tier"
  type        = string
  default     = "Basic"
}