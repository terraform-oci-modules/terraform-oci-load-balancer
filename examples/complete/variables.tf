variable "compartment_id" {
  description = "The OCID of the compartment to create the VCN, reserved IP and load balancer in"
  type        = string
}

variable "certificate_id" {
  description = "OCID of a certificate in the OCI Certificates service, valid for the hostnames under domain_name"
  type        = string
}

variable "domain_name" {
  description = "Domain the virtual hosts live under (www.<domain_name> and api.<domain_name>)"
  type        = string
  default     = "example.com"
}
