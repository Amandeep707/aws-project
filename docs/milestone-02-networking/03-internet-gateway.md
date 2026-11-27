# 2.3 Internet Gateway and Route Tables: Revision Notes

> The **Internet Gateway (IGW)** connects a VPC to the internet. **Route tables** decide which subnets use it. Together they make a subnet "public".

---

## 1. The services in one minute

### Internet Gateway
- **One per VPC.** It attaches to the VPC (not to a subnet or AZ). It's **free**, and AWS makes it highly available and horizontally scaled, with **no bandwidth limit**.
- For IPv4 it does **1:1 NAT**: an instance only knows its private IP. The IGW maps it to the instance's public IP or EIP.
- **Two-way traffic:** the internet can start connections to public IPs. Security groups decide whether they're allowed.
- **IPv6:** addresses are globally unique, so there's no NAT. For outbound-only IPv6, use an **egress-only IGW** (stateful, free hourly).

### Route tables
- A list of **destination → target** rules. Each subnet is associated with **exactly one** route table.
- **Longest prefix match wins.** For the same prefix, static routes beat propagated ones (VGW or TGW).
- The **local route** (the VPC CIDR) always exists. You can now add **more specific** routes inside the VPC CIDR to send traffic between subnets through an appliance.
- **Main route table:** used by every subnet with no explicit association.
- **Gateway (edge) route table:** associated with the IGW or VGW itself. Used for **ingress routing**, which sends inbound internet traffic through a firewall appliance before it reaches the subnet.
- **Targets:** `igw`, `nat`, `vpce` (gateway endpoint), `pcx` (peering), `tgw`, `vgw`, `eni`, `gwlbe` (Gateway Load Balancer endpoint), `eigw`, prefix lists as destinations.

## 2. Key facts and limits

| Item | Value |
|------|-------|
| IGWs per VPC | 1 |
| Route tables per VPC | 200 |
| Routes per route table | 50 (adjustable, up to 1,000) |
| Public IPv4 charge | **~USD 0.005/hour per address** (in use or idle), since Feb 2024 |
| Elastic IPs per region | 5 (soft limit) |
| Auto-assigned public IP | **changes on stop and start**. An EIP is static until you release it |

## 3. Architect view

### The reachability checklist (all must be true)
1. The IGW is attached to the VPC.
2. The subnet's route table has `0.0.0.0/0 → igw`.
3. The resource has a public IPv4 address or EIP.
4. The SG allows the port inbound. SGs are stateful, so replies are automatic.
5. The NACL allows the port inbound **and** the ephemeral return ports outbound.
6. The OS firewall is open and the service is listening.

### Route table design
- **One public route table** for all AZs: the IGW is regional, so every AZ uses the same route.
- **One private route table per AZ:** each AZ points to its own NAT. This contains AZ failures.
- **Explicitly associate every subnet.** Keep the main route table local-only, so a new subnet is never public by accident.

### Inspecting internet traffic
- **Inbound:** ingress routing. An edge route table on the IGW sends traffic for the app subnets to a **Gateway Load Balancer endpoint** or an **AWS Network Firewall** endpoint.
- **Centralised:** an inspection VPC behind a TGW with **appliance mode** on, which keeps both directions of a flow in the same AZ, as stateful inspection requires.

### Governance
- **VPC Block Public Access:** blocks IGW and egress-only IGW traffic per account and region, with exclusions for approved VPCs or subnets.
- **SCPs:** deny `CreateInternetGateway` and `AttachInternetGateway` outside the network account.
- **Config and Security Hub:** EC2.15 flags auto-assign public IP. Other rules flag routes to an IGW in "private" subnets.

## 4. What we built and why

| Resource | Why |
|----------|-----|
| `aws_internet_gateway` | The VPC's single internet door |
| `aws_route_table.public` (one, shared) | The IGW is regional, so one table serves both AZs |
| `aws_route` `0.0.0.0/0 → igw` (standalone resource) | Inline `route {}` blocks make Terraform own the **whole** table and delete routes it didn't create. Standalone routes combine safely. Never mix the two styles on one table |
| `aws_route_table_association` per public subnet | Makes only the public tier public |

## 5. Pitfalls
- An instance in a "public" subnet with no public IP can't be reached.
- Relying on the main route table: someone adds an IGW route to it, and every unassociated subnet becomes public.
- Auto-assigned public IPs change on stop and start, which breaks allow-lists. Use an EIP.
- Unused EIPs and idle public IPs still bill about USD 3.60/month each.
- Asymmetric routing through stateful firewalls: forgetting TGW appliance mode.

## 6. Interview questions

### Fundamentals
**Q: What is an Internet Gateway?**
A managed, redundant, horizontally scaled VPC component for internet access. It does 1:1 NAT for public IPv4. There's one per VPC, it's free, and it has no bandwidth limit.

**Q: IGW vs NAT gateway?**
- **IGW:** two-way, used by resources that have public IPs, VPC-wide, free.
- **NAT gateway:** outbound-only for private resources, zonal, charged per hour and per GB. It sits in a public subnet and itself uses the IGW.

**Q: How is a route chosen?**
Longest prefix match. The local route always covers the VPC CIDR. For the same prefix, static routes are preferred over propagated ones.

**Q: Public IP vs Elastic IP?**
An auto-assigned public IP is released when the instance stops. An EIP is static, belongs to your account, and can be moved between resources. Both are charged as public IPv4.

### Scenario and design
**Q: An instance in a public subnet can't be reached from the internet. Debug it.**
1. Work through the six-point checklist above.
2. Run **Reachability Analyzer** from the IGW to the ENI, which finds the blocking component.
3. Check Flow Logs for REJECT records.

**Q: How do you make IPv6 instances outbound-only?**
Route `::/0 → egress-only IGW`. It's stateful outbound for IPv6, with no NAT needed.

**Q: Security requires all inbound web traffic to pass through a firewall before the ALB. Design it.**
- **Ingress routing:** an edge route table associated with the IGW routes the ALB subnets' CIDRs to **Network Firewall** or **GWLB endpoints** in a firewall subnet.
- The ALB subnet route table returns traffic through the same endpoint, giving symmetric routing.
- **Alternative:** put AWS WAF on the ALB or CloudFront for layer 7 filtering.

### Architect deep-dive
**Q: How do you stop accidental internet exposure across 100 accounts?**
- **Prevent:**
  - VPC Block Public Access.
  - SCPs denying IGW create/attach in workload accounts.
  - Centralised ingress (CloudFront and ALB in an edge account) and egress through TGW.
- **Detect:** Config, Security Hub, and Network Access Analyzer scopes ("any path from an IGW to the data tier").

**Q: Why might you add a route more specific than the VPC CIDR?**
To send east-west traffic between subnets through an inspection appliance or Network Firewall in the same VPC. AWS supports routes more specific than the local route for this.

## 7. Cheat sheet
- IGW: one per VPC, free, HA, no bandwidth limit, 1:1 NAT for public IPv4, two-way.
- Egress-only IGW: outbound-only for IPv6.
- Public subnet = route to the IGW. Reachable = IGW + route + public IP + SG + NACL + OS.
- Longest prefix wins. The local route always exists. More-specific-than-local routes allowed for appliances.
- One public route table, one private route table per AZ, explicit associations, main route table local-only.
- Every public IPv4 costs ~USD 0.005/hour. Auto IPs change on stop and start.
- Ingress routing (edge association) + GWLB or Network Firewall for inbound inspection. TGW appliance mode for symmetric flows.
