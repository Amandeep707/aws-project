# 2.5 Security Groups and Network ACLs: Revision Notes

> Routes decide **where** traffic can go. Security groups and NACLs decide **whether it's allowed**. A packet must pass both.

---

## 1. The services in one minute

| | Security group (SG) | Network ACL (NACL) |
|---|---|---|
| Attached to | **ENI** (instance, ALB, RDS, Lambda, endpoint, EKS pod) | **Subnet** |
| State | **Stateful**: replies are automatic | **Stateless**: replies need their own rule |
| Rules | Allow only | **Allow and deny** |
| Evaluation | All rules together. Any allow is enough | In `rule_no` order. **First match wins**. Implicit `*` deny at the end |
| New one, by default | No inbound, all outbound | Default NACL: allow all. **Custom** NACL: deny all |
| Sources | CIDR, **another SG**, prefix list | CIDR only |
| Role | Primary, fine-grained control | Coarse subnet guard rail, explicit denies |

Packet path between subnets:
```text
src ENI → SG(src, egress) → NACL(src subnet, out) → NACL(dst subnet, in) → SG(dst, ingress) → dst ENI
```
- Traffic **inside the same subnet** doesn't pass through any NACL.
- NACLs also **don't filter** traffic to the Amazon DNS resolver, IMDS or Time Sync.

## 2. Key facts and limits

| Item | Default |
|------|---------|
| SGs per ENI | 5 (adjustable, up to 16) |
| Rules per SG | 60 inbound + 60 outbound (adjustable). Total per ENI capped (~1,000) |
| NACL rules | 20 per direction (adjustable, up to 40) |
| NACLs per subnet | exactly 1 |
| Rule changes | SG changes apply immediately. Existing **tracked** connections may survive an SG rule removal. NACL changes cut traffic immediately |
| Cost | free |

**Ephemeral ports:** the client picks a random high source port.
- Linux: 32768-60999.
- Windows: 49152-65535.
- NAT gateways and ELBs: **1024-65535**.

Stateless NACLs must allow **1024-65535** for return traffic. Missing it is the classic NACL outage.

## 3. Architect view

### SG referencing over CIDRs
`app-sg` allows the app port **from `alb-sg`**, not from the ALB subnet CIDR:
- It follows the resource. ALB and Auto Scaling IPs change, and the rule stays correct.
- Other things in the same subnet don't get the same access.
- It works **within a VPC**, across **same-region peering**, and across **Transit Gateway** (once the feature is enabled).

### Defence in depth for a 3-tier app
```text
Edge:   CloudFront + AWS WAF + Shield        (L7 filtering, DDoS, IP reputation)
Subnet: NACLs                                (coarse allow, explicit deny, data-tier lock)
ENI:    SG chain  alb-sg → app-sg → db-sg    (least privilege, identity-like)
Egress: Network Firewall / DNS Firewall       (domain allow-lists)
Host:   OS firewall, IMDSv2, SSM instead of SSH
```

### Design rules
- **Lock down the default SG** (no rules: CIS 5.4, Security Hub EC2.2).
- **No `0.0.0.0/0` inbound** except on internet-facing load balancers. No SSH or RDP from the internet: use **SSM Session Manager**.
- **Restrict egress** where you can. Databases need **no egress** at all, because SGs are stateful.
- **Keep NACLs simple.** Tight NACLs plus ephemeral ports are an outage risk. Use them for tier-level boundaries and denies.
- **At scale:**
  - **AWS Firewall Manager:** organisation-wide SG policies and audits.
  - **Managed prefix lists:** share CIDR sets across rules.
  - **Config and Security Hub:** detect drift.
  - **EKS:** **security groups for pods** give pod-level SGs.

### Blocking an IP
- SGs **can't deny**.
- Use a NACL deny rule with a lower number than the allows. It's subnet-level and limited to about 20 rules.
- At scale, use **WAF IP sets** on the ALB or CloudFront. Network Firewall also works.

## 4. What we built and why

| Component | Rules | Why |
|-----------|-------|-----|
| Default SG | none | Anything launched without an SG is isolated |
| `alb-sg` | in 443 and 80 from `0.0.0.0/0`. Out: app port → `app-sg` only | The only internet-facing SG. It can only forward to the app tier |
| `app-sg` | in app port from `alb-sg`. Out: all | Reachable only through the ALB. Needs egress for updates and AWS APIs |
| `db-sg` | in DB port from `app-sg`. **No egress** | Replies still work (stateful). The DB can never start a connection |
| `vpce-sg` | in 443 from the VPC CIDR | For interface endpoint ENIs (step 2.6) |
| Public NACL | in: VPC all, 443, 80, 1024-65535. Out: all | Loose. The SGs do the fine-grained work |
| Private NACL | in: VPC all, 1024-65535 (NAT replies). Out: all | Loose |
| **Data NACL** | in: DB port from **private CIDRs only**. Out: 1024-65535 to private CIDRs only | Real guard rail. Even if `db-sg` were opened to the world, only the app subnets reach the DB |

Terraform choices:
- **Standalone `aws_vpc_security_group_*_rule` resources.** They avoid the `alb-sg ↔ app-sg` dependency cycle, and each rule has its own lifecycle.
- Terraform **removes** AWS's default allow-all egress on new SGs, which is why `db-sg` really has none.
- **NACLs use inline rules**, because the NACL should own its full rule set. A `dynamic` block generates one rule per private CIDR.

Step 2.7 tests:
- T5: public (`alb-sg`) → app:8080 **works**.
- T6: public → db:5432 **times out**.
- T8: app → db:5432 **works**.

## 5. Pitfalls
- Forgetting NACL **return** rules (ephemeral ports), so connections **hang**.
- Ephemeral range too narrow (32768+), which breaks traffic through NAT and ELB (they use 1024+).
- Opening SGs by CIDR to whole subnets instead of referencing SGs.
- SSH open to `0.0.0.0/0`.
- An unused default SG left with its default rules.
- Assuming NACLs filter same-subnet traffic, or traffic to IMDS and DNS.

## 6. Interview questions

### Fundamentals
**Q: Security group vs NACL?**
- **SG:** stateful, ENI-level, allow-only, all rules evaluated, can reference SGs.
- **NACL:** stateless, subnet-level, allow and deny, ordered with first match wins, CIDR-only.

**Q: What does stateless mean in practice?**
The reply is a separate packet that must match a rule. For inbound 443, a NACL needs inbound 443 **and** outbound 1024-65535.

**Q: Why open 1024-65535 on NACLs?**
Clients use random high source ports, and replies go back to them. NAT gateways and ELBs use the full 1024-65535 range.

**Q: Connection timeout vs connection refused?**
- **Timeout:** packets are silently dropped by an SG, a NACL or routing.
- **Refused:** a TCP RST came back, so the host was reached and nothing listens on that port.

### Scenario and design
**Q: App → DB connections hang, but the SGs look right.**
1. Check the data subnet NACL's **outbound** ephemeral rule to the app subnets.
2. Check the app subnet NACL's **inbound** ephemeral rule.
3. Use Flow Logs: REJECT on the reply packets confirms a NACL problem.
4. Run Reachability Analyzer for the exact blocking rule.

**Q: Block an attacker's IP range immediately.**
- **Immediately:** a NACL deny rule numbered below the allows, on the public subnets.
- **At scale:** a WAF IP set on CloudFront or the ALB. Shield Advanced for DDoS.

**Q: Hundreds of microservices need least-privilege east-west access.**
- Each service gets its own SG, with ingress that references the caller's SG.
- Managed prefix lists for shared CIDRs.
- EKS: security groups for pods, or network policies.
- At the app layer: VPC Lattice with IAM auth policies.
- Firewall Manager to audit across the organisation.

### Architect deep-dive
**Q: How do you govern SGs across 100 accounts?**
- **Firewall Manager** policies: a baseline SG, auditing for over-permissive rules, auto-remediation.
- **SCPs** limiting who can modify network resources.
- **Detection:** Config rules (for example `restricted-ssh`, `vpc-default-security-group-closed`), Security Hub, Network Access Analyzer.

**Q: Why remove all rules from the default SG?**
Resources launched without an explicit SG get the default SG. Allowing same-SG traffic between such resources is an unplanned lateral movement path. Empty rules mean "isolated by default".

**Q: Do NACL changes affect existing connections? Do SG changes?**
- **NACL:** yes, immediately, because every packet is evaluated.
- **SG:** connection tracking means some existing flows survive the removal of a rule. Untracked flows (for example with `0.0.0.0/0` both ways) are evaluated per packet.

**Q: When do you need AWS Network Firewall on top of SGs and NACLs?**
- Domain-based egress filtering.
- IDS/IPS (Suricata rules).
- Central inspection of traffic between VPCs or to the internet.
- Compliance requirements for a stateful firewall with logging.

## 7. Cheat sheet
- SG: stateful, ENI, allow-only, SG references. NACL: stateless, subnet, allow and deny, ordered, CIDR-only.
- A custom NACL denies all by default. The default NACL allows all. The default SG allows self plus all out, so lock it down.
- Ephemeral ports 1024-65535 for NACL return traffic.
- Same-subnet traffic skips NACLs. NACLs don't filter DNS, IMDS or Time Sync.
- Timeout = dropped. Refused = reached, but nothing listening.
- SG chain alb → app → db. The DB has no egress. The data NACL is the backstop.
- Blocking IPs: NACL deny (small scale) or WAF (scale). SGs can't deny.
- Org scale: Firewall Manager, Config, Security Hub, Network Access Analyzer.
