# Milestone 2 Summary: AWS Networking

> A Terraform-managed, three-tier VPC across 2 AZs in `ap-southeast-2`, with internet ingress, private egress, private AWS service access, two firewall layers, and a validated test matrix. Cost while idle: **USD 0**.

---

## 1. Architecture

```text
                                   Internet
                                      │
                               ┌──────┴──────┐
                               │   dev-igw   │
                               └──────┬──────┘
 VPC dev-vpc 10.10.0.0/16             │                        DNS resolver 10.10.0.2
┌─────────────────────────────────────┼───────────────────────────────────────────────┐
│            AZ ap-southeast-2a       │             AZ ap-southeast-2b                │
│ ┌─ public 10.10.0.0/24 ─────────────┴─┐  ┌─ public 10.10.1.0/24 ─────────────────┐  │
│ │ [NAT + EIP] (toggle)   [ALB later]  │  │ [ALB later]                           │  │
│ └───────────────▲─────────────────────┘  └───────────────────────────────────────┘  │
│   public-rt: local, 0.0.0.0/0→igw  ·  public NACL  ·  alb-sg (80/443 in)            │
│                 │                                                                   │
│ ┌─ private 10.10.16.0/20 ─────────────┐  ┌─ private 10.10.32.0/20 ───────────────┐  │
│ │ app / EKS later                     │  │ app / EKS later                       │  │
│ └─────────────────────────────────────┘  └───────────────────────────────────────┘  │
│   private-rt-2a / -2b: local, 0.0.0.0/0→nat (both → NAT in 2a), pl-s3→vpce-s3       │
│   private NACL  ·  app-sg (app port from alb-sg)  ·  [SSM endpoints] (toggle)       │
│                                                                                     │
│ ┌─ data 10.10.64.0/24 ────────────────┐  ┌─ data 10.10.65.0/24 ──────────────────┐  │
│ │ RDS later                           │  │ RDS later                             │  │
│ └─────────────────────────────────────┘  └───────────────────────────────────────┘  │
│   data-rt: local ONLY  ·  data NACL (db port from private CIDRs only)               │
│   db-sg (db port from app-sg, no egress)                                            │
│                                                                                     │
│   S3 gateway endpoint (free) ── attached to private route tables only               │
└─────────────────────────────────────────────────────────────────────────────────────┘

SG chain:  internet ─443/80─► alb-sg ─8080─► app-sg ─5432─► db-sg   (default SG: no rules)
```

## 2. What was built (by step)

| Step | Built | Key decision |
|------|-------|--------------|
| [2.1 VPC](01-vpc.md) | `10.10.0.0/16`, DNS support and hostnames on | Non-default, non-overlapping CIDR, sized for EKS |
| [2.2 Subnets](02-subnets.md) | 3 tiers × 2 AZs (public /24, private /20, data /24) | Tiering for defence in depth. Big private subnets for pods. Gaps for growth |
| [2.3 IGW + routes](03-internet-gateway.md) | IGW, one public route table, `0.0.0.0/0 → igw` | Standalone `aws_route`. Explicit associations |
| [2.4 NAT](04-nat-gateway.md) | Single NAT + EIP (toggle), private route table per AZ, local-only data route table | Cost toggle. A route table per AZ is ready for NAT per AZ |
| [2.5 SG + NACL](05-security-groups-nacls.md) | Default SG locked, `alb → app → db` SG chain, NACL per tier | SG referencing. The DB has no egress. The data NACL is the backstop |
| [2.6 Endpoints](06-vpc-endpoints.md) | S3 gateway endpoint (free). SSM interface endpoints (toggle) | Free S3 path that bypasses the NAT. Fully private option |
| [2.7 Validation](07-connectivity-test.md) | One temporary instance per tier, SSM-only, IMDSv2, 14-test matrix | Test with the **real** SGs. Positive and negative tests. Destroy after |

## 3. Design decisions (ADR style)

| # | Decision | Alternatives | Why | Revisit when |
|---|----------|--------------|-----|--------------|
| 1 | `10.10.0.0/16` per environment | `10.0.0.0/16`, smaller /20 | Avoids overlap for future peering or TGW. Room for EKS | Multi-account: move to IPAM pools |
| 2 | **2 AZs** | 3 AZs | Halves NAT and endpoint cost in dev. Still HA for ALB, RDS, EKS | Production: use 3 AZs |
| 3 | 3 tiers (public, private, data) | 2 tiers | The data tier has no internet path, so mistakes can't expose it | — |
| 4 | **Single NAT**, toggleable | NAT per AZ, NAT instance | ~USD 43/month saved. Off when idle | Production: NAT per AZ, or central egress |
| 5 | Route table per AZ for private | One shared private route table | Moving to NAT per AZ is a route change only | — |
| 6 | Every subnet explicitly associated | Rely on the main route table | No accidental public subnets | — |
| 7 | SG referencing (`alb → app → db`) | CIDR-based rules | Follows the resources. Least privilege | Microservices: per-service SGs or Lattice |
| 8 | Loose public and private NACLs, strict data NACL | Strict everywhere | NACL complexity causes outages. Strict only where it matters | — |
| 9 | S3 gateway endpoint always on | NAT only | Free. Cuts NAT cost. Works with the NAT off | — |
| 10 | Interface endpoints behind a toggle | Always on | ~USD 57/month for 3 services × 2 AZs | Private EKS: add ECR, STS, Logs |
| 11 | SSM Session Manager, no SSH | Bastion host | No inbound ports or keys. IAM-controlled and audited | — |
| 12 | Terraform: `modules/vpc` + `environments/dev`, separate state key | One flat config | Reusable module. Per-environment blast radius | Add `test` and `prod` environments |

## 4. Security posture

| Layer | Control |
|-------|---------|
| Routing | Only public subnets route to the IGW. The data tier has no route out at all |
| Public exposure | Auto-assign public IP only on public subnets. No workload has a public IP |
| SG | Default SG has no rules. Least-privilege chain. DB has no egress |
| NACL | The data tier only accepts the DB port from the private CIDRs |
| Access | SSM only. IMDSv2 required. Encrypted EBS. IAM roles, no keys |
| AWS services | S3 through the gateway endpoint. Optional fully private SSM |

## 5. Cost model (ap-southeast-2, approx.)

| Component | Cost | State |
|-----------|------|-------|
| VPC, subnets, IGW, route tables, SGs, NACLs, S3 gateway endpoint | free | always on |
| NAT gateway + EIP | ~USD 0.064/hour (~USD 47/month) + USD 0.059/GB | `enable_nat_gateway`: **off** |
| SSM interface endpoints (3 × 2 AZs) | ~USD 0.078/hour (~USD 57/month) | `enable_interface_endpoints`: **off** |
| Test instances (3 × t3.micro + public IP) | ~USD 0.05/hour | `-var enable_connectivity_test=true` only |
| **Idle total** | **USD 0** | |

The pattern used: anything that bills hourly sits behind a boolean, and the module defaults to `false`.

## 6. Terraform structure

```text
enterprise-aws-platform/
├── bootstrap/terraform-state/     S3 state bucket (versioned, encrypted, native lockfile)
├── modules/
│   ├── vpc/                       main.tf (VPC, subnets, IGW, NAT, route tables), security_groups.tf,
│   │                              nacls.tf, endpoints.tf, variables.tf, outputs.tf
│   └── connectivity-test/         temporary test instances, IAM role, user_data
└── environments/dev/              root module: backend key environments/dev/terraform.tfstate
```

Patterns worth explaining in an interview:
- **`for_each` keyed by AZ, not `count`:** stable addresses, so adding or removing an AZ never replaces the others.
- **Standalone rule and route resources:** avoid dependency cycles, and avoid Terraform deleting routes added by others (such as endpoint routes).
- **Toggles:** conditional `for_each` (`cond ? toset(x) : toset([])`), and `count` on a whole module.
- **`depends_on`** only for hidden dependencies (NAT and EIP need the IGW).
- **`lifecycle.ignore_changes = [ami]`:** stops instance replacement every time a new AMI is released.
- **Validation blocks:** catch a bad CIDR or mismatched list lengths at plan time.

## 7. Production gaps (what I'd change for prod)

| Gap | Production approach |
|-----|---------------------|
| 2 AZs | **3 AZs**, static stability |
| Single NAT | **NAT per AZ**, or central egress VPC through TGW with Network Firewall |
| No traffic logs | **VPC Flow Logs** to a central log archive S3 bucket, queried with Athena, with alerts |
| No egress filtering | **AWS Network Firewall** domain allow-list + Route 53 DNS Firewall |
| Default endpoint policy | Endpoint policy restricted to org resources. Bucket policies with `aws:SourceVpce` |
| Manual CIDRs | **VPC IPAM** pools per region and environment |
| Single account | Organizations + Control Tower. Network account with **TGW** or **VPC sharing (RAM)** |
| Public exposure guard rails | **VPC Block Public Access**, SCPs on IGW and NAT creation, Config + Security Hub |
| `app-sg` egress all | Restrict to 443 + DB port once the dependencies are known |
| HTTP 80 on the ALB | HTTPS only, with an ACM certificate (Milestone 4), and 80 → 443 redirect |
| Edge security | CloudFront + AWS WAF + Shield in front of the ALB |
| Manual testing | Network Access Analyzer scopes + automated connectivity tests in CI |

## 8. Top interview questions (index)

| Topic | Question | Doc |
|-------|----------|-----|
| VPC | Design a network for 40 accounts across 2 regions | [01](01-vpc.md) |
| VPC | Peering vs TGW vs PrivateLink vs Lattice | [01](01-vpc.md) |
| VPC | Overlapping CIDRs after an acquisition | [01](01-vpc.md), [04](04-nat-gateway.md) |
| Subnets | Subnet layout for 3-tier + EKS, and IP exhaustion | [02](02-subnets.md) |
| Subnets | 2 AZs vs 3, static stability | [02](02-subnets.md) |
| IGW / routes | What makes a subnet public, the reachability checklist | [03](03-internet-gateway.md) |
| IGW / routes | Inspecting inbound traffic (ingress routing, GWLB) | [03](03-internet-gateway.md) |
| NAT | NAT HA, centralised egress vs per-VPC NAT | [04](04-nat-gateway.md) |
| NAT | Cutting a USD 5k/month NAT bill | [04](04-nat-gateway.md) |
| SG / NACL | Stateful vs stateless, ephemeral ports, timeout vs refused | [05](05-security-groups-nacls.md) |
| SG / NACL | Governing SGs across 100 accounts | [05](05-security-groups-nacls.md) |
| Endpoints | Gateway vs interface, fully private EKS | [06](06-vpc-endpoints.md) |
| Endpoints | S3 data perimeter, centralised endpoints | [06](06-vpc-endpoints.md) |
| Validation | Proving no exposure, SSM without SSH, IMDSv2 | [07](07-connectivity-test.md) |
| Validation | Continuous network compliance | [07](07-connectivity-test.md) |

## 9. The 60-second explanation

> "I built a three-tier VPC in Sydney with Terraform: `10.10.0.0/16` across two AZs, with public, private and isolated data subnets. Only the public tier routes to the Internet Gateway. Private subnets get outbound-only access through a NAT gateway, and the data tier has no route out at all. Access is least privilege through a security group chain, ALB to app to DB. The DB has no egress. A strict NACL on the data tier is a second, independent layer. S3 traffic goes through a free gateway endpoint, and SSM can run fully privately through interface endpoints. Instances are reached only through Session Manager, with IMDSv2 enforced. I validated it with a test matrix of one instance per tier using the real security groups. Anything billed hourly is behind a Terraform toggle, so the environment costs nothing when idle. For production I'd go to three AZs, NAT per AZ or central egress with Network Firewall, Flow Logs, IPAM, and multi-account Transit Gateway."
