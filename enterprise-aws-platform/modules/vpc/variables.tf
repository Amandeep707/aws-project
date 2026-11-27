variable "name" {
  description = "Name prefix for every resource (e.g. \"dev\")."
  type        = string
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC (AWS allows /16 to /28)."
  type        = string

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR, e.g. 10.10.0.0/16."
  }
}

variable "azs" {
  description = "Availability Zones to spread subnets across (e.g. [\"ap-southeast-2a\", \"ap-southeast-2b\"])."
  type        = list(string)

  validation {
    condition     = length(var.azs) >= 2
    error_message = "Use at least 2 AZs for high availability (EKS and ALB require 2)."
  }
}

variable "public_subnet_cidrs" {
  description = "One CIDR per AZ for the public tier, in the same order as azs."
  type        = list(string)

  validation {
    condition     = length(var.public_subnet_cidrs) == length(var.azs)
    error_message = "public_subnet_cidrs needs exactly one CIDR per AZ."
  }
}

variable "private_subnet_cidrs" {
  description = "One CIDR per AZ for the private (app/EKS) tier, in the same order as azs."
  type        = list(string)

  validation {
    condition     = length(var.private_subnet_cidrs) == length(var.azs)
    error_message = "private_subnet_cidrs needs exactly one CIDR per AZ."
  }
}

variable "data_subnet_cidrs" {
  description = "One CIDR per AZ for the data (database) tier, in the same order as azs."
  type        = list(string)

  validation {
    condition     = length(var.data_subnet_cidrs) == length(var.azs)
    error_message = "data_subnet_cidrs needs exactly one CIDR per AZ."
  }
}

variable "enable_nat_gateway" {
  description = "Create NAT gateway(s) so private subnets get outbound internet. COSTS MONEY (~USD 43/month per NAT)."
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "true = one NAT in the first AZ shared by all AZs (cheap). false = one NAT per AZ (highly available)."
  type        = bool
  default     = true
}

variable "app_port" {
  description = "Port the app listens on. The ALB forwards to it; the app SG accepts it from the ALB only."
  type        = number
  default     = 8080

  validation {
    condition     = var.app_port >= 1 && var.app_port <= 65535
    error_message = "app_port must be between 1 and 65535."
  }
}

variable "db_port" {
  description = "Database port (5432 PostgreSQL, 3306 MySQL). The DB SG and data NACL allow it from the app tier only."
  type        = number
  default     = 5432

  validation {
    condition     = var.db_port >= 1 && var.db_port <= 65535
    error_message = "db_port must be between 1 and 65535."
  }
}

variable "enable_interface_endpoints" {
  description = "Create interface VPC endpoints for interface_endpoint_services. COSTS MONEY (~USD 0.013/hour per service per AZ)."
  type        = bool
  default     = false
}

variable "interface_endpoint_services" {
  description = "AWS services to create interface endpoints for (short names). Default = what SSM Session Manager needs."
  type        = list(string)
  default     = ["ssm", "ssmmessages", "ec2messages"]
}

variable "tags" {
  description = "Extra tags merged onto every resource."
  type        = map(string)
  default     = {}
}
