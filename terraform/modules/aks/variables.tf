variable "name" {
  description = "Cluster name"
  type        = string
}

variable "resource_group_name" {
  description = "Resource group to create the cluster in"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "node_count" {
  description = "Number of worker nodes"
  type        = number
  default     = 1
}

variable "vm_size" {
  description = "VM size for the worker nodes"
  type        = string
}

variable "acr_id" {
  description = "ID of the container registry the cluster may pull images from"
  type        = string
}

variable "enable_gateway_api" {
  description = "Turn on the managed Gateway API (application routing) add-on"
  type        = bool
  default     = false
}