# 2.1 Amazon VPC: Revision Notes

> A VPC is your own logically isolated network in one AWS region. Everything else in networking (subnets, routes, gateways, firewalls) lives inside it.

---

## 1. The service in one minute

- **Scope:** regional. A VPC spans **all AZs** in its region. Subnets are zonal.
- **Address space:** one primary IPv4 CIDR (/16 to /28), with optional secondary CIDRs. IPv6 is optional: AWS provides a /56, or you bring your own (BYOIP or IPAM).
- **Empty by default:** a new VPC has **no internet access**. It gets three free defaults:
  - **main route table**: local route only.
  - **default NACL**: allows everything.
  - **default security group**: allows traffic from members of the same SG, and all outbound.
- **DNS:** the Amazon-provided resolver (Route 53 Resolver) is at **VPC base + 2** (`10.10.0.2`) and at `169.254.169.253`. It's controlled by two attributes:
  - `enableDnsSupport`: the resolver works.
  - `enableDnsHostnames`: instances get DNS names. Interface endpoints with private DNS, and EKS, need **both** on.
- **Default VPC:** AWS creates one per region (`172.31.0.0/16`, with a public /20 subnet in every AZ). It's fine for experiments. Don't use it in production.

## 2. Key facts and limits

| Item | Value |
|------|-------|
| CIDR block size | /16 (65,536 IPs) to /28 (16 IPs) |
| CIDR blocks per VPC | 5 (adjustable, up to 50) |
| VPCs per region | 5 (soft limit) |
| Subnets per VPC | 200 |
| Can you change the primary CIDR? | **No.** You can only add or remove **secondary** CIDRs |
| Cost | The VPC itself is free. You pay for NAT, endpoints, public IPv4, TGW, data transfer |

## 3. Architect view

### CIDR planning: the decision that is hardest to undo
- Use **RFC1918** space (`10/8`, `172.16/12`, `192.168/16`). Make each range **non-overlapping** with every other VPC, every other region, and on-prem.
  Overlapping CIDRs **cannot be routed** through peering, TGW or VPN.
- Plan **per environment and per region** (for example `10.10/16` dev, `10.20/16` test, `10.30/16` prod) so routes can be summarised.
- Size for **EKS**: with the VPC CNI, every pod takes a VPC IP. Big private subnets, or a secondary CIDR (`100.64.0.0/10`) for pods.
- At enterprise scale, use **AWS VPC IPAM**: a hierarchy of pools (org → region → environment), automatic allocation, overlap detection, compliance reports.

### How many VPCs, and where?
- **Isolation strength:** separate **accounts** are stronger than separate VPCs, which are stronger than separate subnets. AWS best practice: one account per workload per environment (Organizations / Control Tower).
- **VPC sharing (AWS RAM):** a central network account owns the VPC and shares **subnets** with workload accounts. You get fewer VPCs and fewer TGW attachments, and the network team keeps control while app teams manage their own resources.

### Connecting VPCs

| Option | Transitive? | Overlapping CIDRs? | Scale | Use when |
|--------|-------------|--------------------|-------|----------|
| **VPC peering** | No | No | 1:1 mesh (max 125 per VPC) | A few VPCs, lowest latency, no data processing fee within an AZ |
| **Transit Gateway** | Yes (hub and spoke) | No | Thousands of attachments, route tables for segmentation | Many VPCs, on-prem via DX/VPN, central egress or inspection |
| **PrivateLink** | N/A (one service, one direction) | **Yes** | Per service | Expose **one service** to other VPCs or accounts, SaaS, overlapping networks |
| **VPC Lattice** | N/A (app layer) | Yes | Service network | Service-to-service HTTP/gRPC with IAM auth across accounts |
| **Cloud WAN** | Yes, global | No | Global, policy-based | Multi-region global WAN managed as policy |

Peering rules interviewers like to check:
- It is **not transitive**: A↔B and B↔C does not give A↔C.
- There is **no edge-to-edge routing**: you can't use the peer's IGW, NAT, VPN or DX.

### Visibility
- **VPC Flow Logs** (VPC, subnet or ENI level, delivered to CloudWatch, S3 or Firehose) record **metadata only**: 5-tuple, bytes, ACCEPT or REJECT.
  They do **not** capture traffic to the Amazon DNS resolver, IMDS (`169.254.169.254`), Time Sync, or DHCP.
- **Traffic Mirroring** gives full packet capture for IDS or forensics.
- **Reachability Analyzer** proves whether A can reach B by analysing configuration, without sending packets.
- **Network Access Analyzer** finds unintended paths, for example "anything reachable from an IGW".

## 4. What we built and why

| Setting | Value | Why |
|---------|-------|-----|
| CIDR | `10.10.0.0/16` | Avoids the common `10.0.0.0/16`. Leaves `10.20`, `10.30` for other environments. /16 gives room for EKS pods |
| `enable_dns_support` | true | Amazon resolver at `10.10.0.2` |
| `enable_dns_hostnames` | true | Needed for interface endpoints with private DNS (step 2.6) and EKS |
| Default SG | rules removed (step 2.5) | CIS benchmark: anything launched without an SG gets no access |
| Terraform | `modules/vpc` (reusable), `environments/dev` (root module, own state key) | One module, many environments. A separate state per environment limits the blast radius |

## 5. Pitfalls
- Picking `10.0.0.0/16` everywhere, then needing peering or TGW: overlap means you have to re-IP.
- A VPC CIDR that's too small for EKS, then running out of IPs.
- Leaving the default SG open, or launching production into the default VPC.
- Turning off `enableDnsHostnames`: interface endpoint private DNS and EKS break.
- Changing the primary CIDR in Terraform forces a **replace** of the VPC and everything in it.

## 6. Interview questions

### Fundamentals
**Q: What is a VPC, and what is its scope?**
A logically isolated virtual network. It is regional, spans all AZs, and owns one or more CIDR blocks. Subnets are zonal.

**Q: Does a new VPC have internet access?**
No. It needs an IGW, a `0.0.0.0/0` route to the IGW in the subnet's route table, a public IP on the resource, and SGs and NACLs that allow the traffic.

**Q: What does AWS create automatically with a VPC?**
A main route table (local route), a default NACL (allow all), and a default SG (same-SG inbound, all outbound). There is also a DHCP options set that points to AmazonProvidedDNS.

**Q: Can you change a VPC's CIDR?**
You can't change the primary CIDR. You can add secondary CIDRs (some ranges are restricted depending on the primary) and remove them later.

### Scenario and design
**Q: You're designing the network for 40 accounts across 2 regions. Walk through it.**
1. **Accounts:** AWS Organizations and Control Tower, with a dedicated **network account**.
2. **Addressing:** IPAM pools per region and environment, so no CIDR ever overlaps.
3. **Regional hubs:** one Transit Gateway per region, peered between regions. TGW route tables separate prod, non-prod and shared services.
4. **Shared VPCs:**
   - **Egress VPC:** NAT, optionally AWS Network Firewall.
   - **Inspection VPC:** a TGW in appliance mode sends traffic through it.
   - **Shared services VPC:** DNS resolvers and central interface endpoints.
5. **Hybrid:** Direct Connect to on-prem with Site-to-Site VPN as backup. Route 53 Resolver rules shared through RAM.
6. **Logs and guard rails:** Flow Logs to a central log archive account. SCPs stop workload accounts from creating IGWs.

**Q: Peering or Transit Gateway?**
- **Peering:** a handful of VPCs, maximum throughput, no hourly or per-GB processing fee. But it's non-transitive and doesn't scale: a full mesh needs N(N-1)/2 connections.
- **TGW:** many VPCs, on-prem connectivity, central egress or inspection, segmentation through route tables. It costs an hourly fee per attachment plus about USD 0.02/GB processed.

**Q: Two VPCs (after an acquisition) both use `10.0.0.0/16`. How do they communicate?**
- **PrivateLink:** expose specific services behind an NLB. Overlap doesn't matter.
- **Private NAT gateway:** translate to a non-overlapping routable range through TGW.
- **VPC Lattice:** for service-to-service traffic.
- **Re-IP:** the long-term fix.
- Peering and TGW **cannot** route overlapping CIDRs.

**Q: EKS has exhausted the VPC's IPs. Options?**
- Add a **secondary CIDR** from `100.64.0.0/10` and use VPC CNI **custom networking**, so pods use separate subnets.
- **Prefix delegation** (/28 prefixes per ENI) packs pods more densely.
- Move to **IPv6** clusters.
- Plan larger private subnets from the start.

### Architect deep-dive
**Q: How do you stop teams from creating their own internet paths?**
- **SCPs:** deny `ec2:CreateInternetGateway`, `AttachInternetGateway` and `CreateNatGateway` in workload accounts, and use central egress.
- **VPC Block Public Access:** blocks IGW traffic per account and region, with exclusions.
- **Detection:** Config rules and Security Hub, plus Network Access Analyzer scopes.

**Q: How do you prove two VPCs are isolated, continuously?**
- Network Access Analyzer scopes, run on a schedule.
- Reachability Analyzer for specific paths.
- Flow Logs queried with Athena for unexpected ACCEPTs.
- Config rules on route tables and SGs.

**Q: What does the VPC resolver do, and how does hybrid DNS work?**
- The Route 53 Resolver at base+2 answers for VPC names, private hosted zones and public DNS.
- **Hybrid:** **inbound endpoints** let on-prem resolve AWS names. **Outbound endpoints** plus **forwarding rules** (shared through RAM) let AWS resolve on-prem names.

## 7. Cheat sheet
- Regional VPC, zonal subnets, /16–/28, primary CIDR immutable.
- New VPC: main route table (local), default NACL (allow all), default SG (self + all out). No internet.
- DNS at base+2. Both DNS attributes must be on for endpoints and EKS.
- Non-overlapping CIDRs everywhere. Use IPAM at scale.
- Peering: non-transitive, no overlap, no edge-to-edge. TGW: transitive hub. PrivateLink: one service, overlap OK.
- Isolation: account > VPC > subnet. VPC sharing via RAM reduces VPC sprawl.
- Flow Logs = metadata (not DNS, IMDS or DHCP). Traffic Mirroring = packets. Reachability Analyzer = config proof.
