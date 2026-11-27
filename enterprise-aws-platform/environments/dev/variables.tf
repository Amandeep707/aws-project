variable "enable_connectivity_test" {
  description = "Create the step 2.7 test instances. COSTS MONEY while true. Turn on per run: terraform apply -var enable_connectivity_test=true"
  type        = bool
  default     = false
}
