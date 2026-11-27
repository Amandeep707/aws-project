# 2.4 NAT Gateway: Revision Notes

> A **NAT gateway** gives private subnets **outbound-only** access to the internet (or to other networks). Nothing from outside can start a connection in.

---

## 1. The service in one minute

- **Managed and zonal:** it lives in **one AZ**, in a **public subnet** for internet NAT. If that AZ fails, every subnet routing through it loses egress.
- **Public NAT:** has an **Elastic IP**. Private IP → NAT (private IP) → IGW (EIP). The internet sees only the EIP.
- **Private NAT** (`connectivity_type = private`): no EIP. It translates to its own private IP to reach other VPCs or on-prem through **TGW or VGW**. It's used to solve **overlapping CIDRs**.
- **No security group.** Control is through route tables, NACLs, and the instance's own SG egress.
- Supports TCP, UDP and ICMP. **No inbound, no port forwarding.**
- **NAT64:** together with DNS64, it lets IPv6-only workloads reach IPv4 services.

Packet path:
```text
private instance → private RT (0.0.0.0/0 → nat) → NAT in public subnet
                 → public RT (0.0.0.0/0 → igw) → IGW (NAT private IP → EIP) → internet
```

## 2. Key facts and limits

| Item | Value |
|------|-------|
| Bandwidth | 5 Gbps baseline, scales automatically to **100 Gbps** |
| Connections | **55,000 simultaneous** to each unique destination (IP, port, protocol) **per IP**. Add up to 8 IPs for more |
| Idle timeout | **350 s**. Use TCP keepalive for long-lived idle connections |
| Port exhaustion | CloudWatch `ErrorPortAllocation` > 0 |
| Cost (Sydney, approx.) | **~USD 0.059/hour (~USD 43/month) + ~USD 0.059/GB processed**, plus the EIP (~USD 0.005/hour) |
| HA | Per AZ only. For HA you deploy **one per AZ** |

AWS has also introduced a **regional availability mode** for NAT gateways, which spans AZs automatically. Check current docs and pricing before you rely on it in a design.

## 3. Architect view

### NAT topologies

| Design | Cost | Resilience | Use |
|--------|------|------------|-----|
| **Single NAT** | 1 × hourly | One AZ is a single point of failure, plus cross-AZ data charges | Dev and test |
| **NAT per AZ** | N × hourly | An AZ failure stays in that AZ, and there are no cross-AZ charges | Production default |
| **Centralised egress VPC** (TGW → egress VPC NATs) | Fewer NATs, **plus TGW per-GB processing** | HA in the egress VPC | Many VPCs, a single egress point to filter and log, fixed egress IPs for partners |
| **NAT instance** | Cheapest at low traffic | You manage HA, patching and scaling. The source/destination check **must be disabled** | Very low budget, or custom NAT features |

### NAT does not filter
A NAT gateway allows **any** destination. For egress control:
- **AWS Network Firewall:** stateful rules, domain allow-lists via TLS SNI or HTTP Host, Suricata rules.
- **Route 53 Resolver DNS Firewall:** blocks name resolution of disallowed domains.
- An explicit proxy (Squid, etc.).

### Cost is the big NAT interview topic
NAT processing (~USD 0.059/GB) is often a surprisingly large bill item. Reduce it with:
1. **S3 and DynamoDB gateway endpoints** (free). This is the biggest win.
2. **Interface endpoints** for heavy AWS API traffic: ECR (container pulls), CloudWatch Logs, STS.
3. ECR **pull-through cache** and image caching on nodes.
4. A NAT **per AZ**, to remove cross-AZ charges.
5. **IPv6 + egress-only IGW**, which has no per-GB processing fee.
6. Find the top talkers: Flow Logs on the NAT ENI, queried with Athena.

## 4. What we built and why

| Decision | Why |
|----------|-----|
| `enable_nat_gateway` toggle (module default `false`) | The NAT bills every hour even when idle. Off between test sessions keeps dev at $0 |
| `single_nat_gateway = true` in dev | Halves the cost. We accept the AZ single point of failure in dev. Prod would use `false` |
| One private route table **per AZ** even with a single NAT | Switching to per-AZ NAT only changes route targets, with no re-association |
| `for_each` keyed by AZ for EIP and NAT | Switching single → per-AZ **adds** a NAT and keeps the existing one |
| Separate **data route table** (local only) | Every subnet is explicitly associated, and the data tier never gets egress |
| `depends_on = [aws_internet_gateway.this]` | A NAT or EIP is useless without the IGW. This also gives the correct destroy order |

Step 2.7 test T7: the private instance in AZ b reaches the internet, and its source IP is the **NAT's EIP**.

## 5. Pitfalls
- Putting the NAT in a **private** subnet: it has no IGW route, so there's no egress.
- A single NAT in production: an AZ outage takes egress down in **every** AZ.
- Huge bills from S3 and ECR traffic going through the NAT instead of endpoints.
- Long-lived idle connections dropped after 350 s, for example database connections to an external host.
- Port exhaustion with many connections to a single destination.
- An Elastic IP left behind after the NAT is deleted is billed while it sits idle.

## 6. Interview questions

### Fundamentals
**Q: Why does a NAT gateway live in a public subnet?**
It needs the public subnet's `0.0.0.0/0 → IGW` route to reach the internet. Private subnets route to the NAT. The NAT routes to the IGW.

**Q: NAT gateway vs NAT instance?**
- **NAT gateway:** managed, scales automatically to 100 Gbps, highly available within its AZ, no SG, no patching.
- **NAT instance:** an EC2 instance. Cheaper at low traffic, but you handle HA, patching and bandwidth limits, and must disable the source/destination check.

**Q: Does a NAT gateway have a security group?**
No. Use NACLs on its subnet, plus the route tables and the instance SGs.

### Scenario and design
**Q: Private instances suddenly can't reach the internet. Debug it.**
1. Private route table: is the `0.0.0.0/0 → nat` route present and not **blackhole**?
2. Is the NAT `available`, and in a public subnet?
3. Does the public route table have `0.0.0.0/0 → igw`?
4. Is the IGW attached?
5. NACLs on **both** subnets: is outbound allowed, and are the inbound ephemeral ports 1024-65535 allowed?
6. Is the instance's SG egress open?
7. NAT CloudWatch metrics: `ErrorPortAllocation`, `PacketsDropCount`.

**Q: A partner wants to allow-list your outbound IPs.**
- Each NAT's EIP is a stable source IP. Per-AZ NAT means several IPs to share.
- With centralised egress, a small fixed set of IPs covers every VPC.
- You can also bring your own IP range (BYOIP).

**Q: Your NAT bill is USD 5,000/month. What do you do?**
1. Use Flow Logs and Athena to find the top destinations.
2. Add the S3 and DynamoDB gateway endpoints.
3. Add ECR, Logs and STS interface endpoints if their volume justifies the hourly cost.
4. Use a pull-through cache.
5. Remove cross-AZ hops by putting a NAT in each AZ.
6. Consider IPv6 egress.

### Architect deep-dive
**Q: Centralised egress through TGW vs a NAT per VPC?**
- **Centralised egress:** fewer NATs, one place to filter and log (Network Firewall), and fixed egress IPs.
  - **Cost:** TGW data processing (~USD 0.02/GB) on top of NAT processing.
  - **Risk:** a shared failure domain.
- **NAT per VPC:** simpler, with no TGW fee, but N × NAT hourly cost and scattered control.
- **Rule of thumb:** many small VPCs and a need for inspection favour centralised egress. A few high-traffic VPCs favour local NAT.

**Q: How do you connect a VPC to on-prem when the CIDRs overlap?**
- Put a **private NAT gateway** in a non-overlapping routable subnet (often a secondary CIDR) and route through TGW, so on-prem only sees the routable range.
- The alternative is PrivateLink, for specific services.

**Q: How do you restrict egress to approved domains?**
AWS Network Firewall in the egress path with a stateful domain allow-list (TLS SNI and HTTP Host), plus Route 53 DNS Firewall. NAT alone can't filter.

## 7. Cheat sheet
- Outbound-only, zonal, lives in a public subnet, has an EIP, no SG.
- 5→100 Gbps, 55k connections per destination per IP (up to 8 IPs), 350 s idle timeout.
- ~USD 0.059/hour + ~USD 0.059/GB (Sydney). It bills while idle.
- HA = one NAT per AZ + a private route table per AZ. A single NAT is a dev-only trade-off.
- Private NAT solves overlapping CIDRs through TGW. NAT64 serves IPv6-only clients.
- No filtering. Use Network Firewall or DNS Firewall for egress control.
- Cut cost: gateway endpoints first, then interface endpoints, caching, per-AZ NAT, IPv6.
