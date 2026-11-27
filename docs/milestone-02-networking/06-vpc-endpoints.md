# 2.6 VPC Endpoints (PrivateLink): Revision Notes

> A **VPC endpoint** lets resources in a VPC reach AWS services (or your own services) privately, **without** an IGW, NAT or public IP.

---

## 1. The service in one minute

### Gateway endpoint: S3 and DynamoDB only
- Works through **routing**: it adds `pl-xxxx (the service's prefix list) → vpce-xxxx` to the route tables you choose.
- **Free.** No ENI, no SG, no DNS change. The instance still resolves the public S3 name, but the **route** sends that traffic to the endpoint.
- Longest prefix: the S3 prefixes beat `0.0.0.0/0`, so S3 traffic skips the NAT.
- **Not transitive:** it can't be used from on-prem (DX or VPN), from peered VPCs, through TGW, or from another region.

### Interface endpoint: AWS PrivateLink, ~100+ services
- An **ENI with a private IP in each subnet** you pick, protected by a **security group**.
- **Private DNS:** the normal hostname (`ssm.ap-southeast-2.amazonaws.com`) resolves to the ENI IPs inside the VPC, so no code changes are needed. It needs `enableDnsSupport` and `enableDnsHostnames`.
- **Charged:** per hour per AZ, plus per GB.
- **Reachable over DX, VPN, peering and TGW**, if DNS is set up for it.

### Related
- **Endpoint policy:** a resource policy on the endpoint. It **limits** what can pass through. It never grants permissions on its own; IAM is still required.
- **Endpoint service (your own PrivateLink):** expose **your** service behind an **NLB** (or GWLB) to other VPCs or accounts.
  - Consumer-initiated, one direction.
  - **Overlapping CIDRs are fine.**
  - Allow-list principals and approve connections.
- **Gateway Load Balancer endpoint:** a route target that sends traffic to inspection appliances.
- **VPC Lattice:** an application-layer (HTTP/gRPC) service network with IAM auth. An alternative to PrivateLink for service-to-service traffic.

## 2. Key facts and limits

| | Gateway | Interface |
|---|---|---|
| Services | S3, DynamoDB | Most AWS services (including S3), your own services, Marketplace |
| Mechanism | Route table entry (prefix list) | ENI + DNS |
| Security | Endpoint policy (+ bucket or resource policy) | **SG** + endpoint policy |
| Cost (Sydney, approx.) | **Free** | **~USD 0.013/hour per AZ** (~USD 9.50/month) + ~USD 0.01/GB |
| From on-prem or peered VPCs | No | Yes |
| Bandwidth | n/a | 10 Gbps per ENI, bursting to 100 Gbps |

## 3. Architect view

### Which endpoints, and when
- **Always** add the S3 and DynamoDB **gateway** endpoints. They're free, and they cut NAT cost and improve security.
- **Fully private EKS** (no NAT) needs:
  - `ecr.api`, `ecr.dkr`, plus the **S3 gateway** endpoint (image layers are stored in S3).
  - `sts` (IRSA / Pod Identity), `ec2`, `elasticloadbalancing`, `logs`.
  - For SSM: `ssm`, `ssmmessages`, `ec2messages`.
- **Cost vs NAT:** an endpoint has a higher hourly cost (per AZ, per service) but is cheaper per GB. High-volume services (ECR, Logs) pay back. A long tail of low-volume services doesn't.

### Centralised interface endpoints (hub and spoke)
- Put the interface endpoints once, in a **shared services VPC**, with **private DNS off**.
- Create **Route 53 private hosted zones** for the service names, pointing to the endpoint, and associate them with every spoke VPC (or use Resolver).
- **Benefit:** N VPCs × M services × AZs becomes M × AZs.
- **Costs:** TGW data processing and a shared dependency.

### Data perimeter (stopping exfiltration)
- **Endpoint policy:** allow only your organisation's resources (`aws:ResourceOrgID` / `aws:ResourceAccount`). Then a stolen credential can't copy data to an **attacker's** bucket through your endpoint.
  Watch out for AWS-owned buckets you depend on, such as Amazon Linux repos and ECR layers.
- **Bucket policy:** deny unless `aws:SourceVpce` (or `aws:SourceVpc`) matches, so data is only reachable from your network.
- **Org-level:** SCPs (identity side) and **Resource Control Policies** (resource side) enforce this across accounts.

### PrivateLink vs peering vs TGW for sharing a service
- **PrivateLink:** expose **one service**. Consumers can't reach anything else. Overlap is OK, it scales to many consumers, and it's the SaaS pattern.
- **Peering and TGW:** full network-level reachability, which needs non-overlapping CIDRs and broader trust.

## 4. What we built and why

| Resource | Why |
|----------|-----|
| S3 **gateway** endpoint on both **private** route tables | Free. S3 bypasses the NAT, and it works with the NAT off |
| **Not** on the data route table | The data tier keeps no egress at all |
| `vpce-sg` (443 from the VPC CIDR), always created | Free. Toggling endpoints doesn't churn the SG |
| `ssm`, `ssmmessages`, `ec2messages` **interface** endpoints behind `enable_interface_endpoints = false` | ~USD 57/month for 3 services × 2 AZs. On only when testing the fully private path |

Step 2.7, Phase B tests (NAT off, interface endpoints on):
- `aws s3 ls` **works** through the gateway endpoint.
- Internet access **times out**.
- `ssm.ap-southeast-2.amazonaws.com` resolves to a **10.10.x.x** ENI IP.
- STS (no endpoint) is unreachable.

## 5. Pitfalls
- Expecting the S3 gateway endpoint to work from on-prem or a peered VPC. It won't; use an S3 **interface** endpoint.
- Turning on private DNS with `enableDnsHostnames` off: the DNS doesn't resolve to the endpoint.
- Interface endpoint SG missing inbound 443 from the clients.
- Default full-access endpoint policy, which leaves an exfiltration path.
- Creating every interface endpoint in every VPC "just in case", which multiplies the hourly cost.
- Bucket policies with `aws:SourceIp` break once traffic goes through an endpoint (private IPs). Use `aws:SourceVpce` instead.

## 6. Interview questions

### Fundamentals
**Q: Gateway vs interface endpoint?**
- **Gateway:** S3 and DynamoDB only, a route table entry, free, not usable from on-prem or peered VPCs.
- **Interface:** an ENI with an SG and private DNS, most services, charged per hour per AZ and per GB, reachable from on-prem.

**Q: How does a private instance reach S3 with no NAT?**
- An S3 gateway endpoint on its route table, plus an IAM role.
- The endpoint and bucket policies must allow it.
- SG egress and the NACL must allow 443 and its return traffic.

**Q: How does private DNS on an interface endpoint work?**
AWS attaches a hidden private hosted zone to the VPC, so the public service name resolves to the endpoint ENI IPs. It needs both VPC DNS attributes on.

### Scenario and design
**Q: Design fully private EKS nodes with no NAT.**
- **Interface endpoints:** ECR api and dkr, STS, EC2, ELB, Logs, SSM ×3.
- **S3 gateway endpoint** for image layers.
- Private API endpoint for the cluster.
- Images pulled from ECR, using a pull-through cache for public images.

**Q: Your company runs 30 VPCs. How do you avoid paying for 30 copies of each interface endpoint?**
- Put the endpoints once in a shared services VPC, with private DNS disabled.
- Route 53 private hosted zones (or Resolver rules) associated with the spokes.
- Spokes reach it through TGW.
- Weigh the TGW per-GB cost against the hourly cost saved.

**Q: Expose an internal API to 200 customer accounts, some with overlapping CIDRs.**
- A PrivateLink **endpoint service** behind an NLB.
- Consumers create interface endpoints in their own VPCs.
- Allow-listed principals, plus acceptance.
- Overlap doesn't matter, and consumers can't reach anything but the API.

### Architect deep-dive
**Q: How do you build an S3 data perimeter?**
- **Endpoint policy:** only org-owned resources.
- **Bucket policy:** deny unless `aws:SourceVpce` matches, or the principal is in the org.
- **Org guard rails:** SCPs and RCPs.
- **Detection:** monitor with CloudTrail data events and Macie.

**Q: PrivateLink vs VPC Lattice?**
- **PrivateLink:** layer 4, one service per endpoint, NLB-based, consumer endpoints per VPC.
- **Lattice:** layer 7 service network, path or host routing, IAM auth policies, many services and consumers, with no per-VPC endpoint per service. It suits microservices across accounts.

**Q: When is an interface endpoint more expensive than NAT?**
When traffic volume is low. The ~USD 0.013/hour per AZ per service outweighs the per-GB savings (USD 0.059 vs USD 0.01). It pays back at roughly 200 GB/month per service per AZ (USD 9.50 ÷ USD 0.049 saved per GB).

## 7. Cheat sheet
- Gateway endpoint: S3 and DynamoDB, a route (prefix list), free, in-VPC only.
- Interface endpoint: ENI + SG + private DNS, ~USD 0.013/hour/AZ + USD 0.01/GB, works from on-prem.
- Endpoint policies restrict. They don't grant. IAM is still required.
- Always add the S3 and DynamoDB gateway endpoints. They're the biggest NAT cost saver.
- Private EKS: ECR api and dkr + S3 gateway + STS + EC2 + ELB + Logs (+ SSM ×3).
- Centralised endpoints: shared VPC + Route 53 private hosted zones + TGW.
- Data perimeter: endpoint policy (`ResourceOrgID`) + bucket policy (`SourceVpce`) + SCPs and RCPs.
- PrivateLink endpoint service behind an NLB = expose one service, overlap OK.
