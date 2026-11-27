variable "name" {
  description = "Name prefix (e.g. \"dev\")."
  type        = string
}

variable "vpc_id" {
  description = "VPC to test."
  type        = string
}

variable "public_subnet_id" {
  description = "Subnet for the public test instance."
  type        = string
}

variable "private_subnet_id" {
  description = "Subnet for the private test instance."
  type        = string
}

variable "data_subnet_id" {
  description = "Subnet for the data test instance."
  type        = string
}

variable "alb_security_group_id" {
  description = "ALB SG. The public instance carries it, so it acts like the ALB in the SG chain."
  type        = string
}

variable "app_security_group_id" {
  description = "App SG, attached to the private instance."
  type        = string
}

variable "db_security_group_id" {
  description = "DB SG, attached to the data instance."
  type        = string
}

variable "app_port" {
  description = "Port the private instance listens on (same as the app SG allows)."
  type        = number
}

variable "db_port" {
  description = "Port the data instance listens on (same as the DB SG allows)."
  type        = number
}

variable "instance_type" {
  description = "Instance type for all test instances."
  type        = string
  default     = "t3.micro"
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}
