variable "load_balancer_type" {
  description = "Passed to the module"
  type        = string
}

variable "attach_new_nsg" {
  description = "Whether to create an NSG and attach it"
  type        = bool
}
