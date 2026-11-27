# 2.2 Subnets: Revision Notes

> A subnet is a slice of the VPC CIDR in **exactly one AZ**. Every ENI (EC2, RDS, ALB node, NAT, EKS pod) gets its IP from a subnet.

---

## 1. The service in one minute

- **Zonal:** one subnet lives in one AZ. It can't span AZs or move to another AZ.
- **Immutable IPv4 CIDR:** you can't resize a subnet. You create a new one and migrate. You **can** add an IPv6 /64 later.
- **"Public" and "private" are not settings.** They are a result of the **route table**:
  - **Public:** the route table has `0.0.0.0/0 → IGW`.
  - **Private:** no IGW route. It may have `0.0.0.0/0 → NAT`.
  - **Isolated:** only the local route.
- **Each subnet has exactly one route table and one NACL.** If you don't associate one, it uses the main route table and the default NACL.
- **Auto-assign public IPv4** (`map_public_ip_on_launch`): a subnet attribute that gives new instances a public IP.

## 2. Key facts and limits

| Item | Value |
|------|-------|
| Size | /28 (16 IPs) to /16 |
| Reserved IPs per subnet | **5**: network (.0), VPC router (.1), DNS (.2), future use (.3), broadcast (last) |
| Usable in /24 and /20 | 251 and 4,091 |
| Subnets per VPC | 200 |
| ALB requirement | subnets in **≥2 AZs**, each **/27 or larger** with **≥8 free IPs** |
| RDS DB subnet group | subnets in **≥2 AZs** |
| EKS | subnets in ≥2 AZs. Public and private subnets tagged `kubernetes.io/role/elb` and `kubernetes.io/role/internal-elb` for load balancer discovery |
| Cross-AZ data | ~USD 0.01/GB **each direction** |

**AZ name vs AZ ID:**
- **AZ name:** `ap-southeast-2a` is mapped to a physical AZ **differently in each account**.
- **AZ ID:** `apse2-az1` is the same physical AZ in every account.
- Use AZ IDs when you coordinate across accounts: RAM sharing, PrivateLink, latency-sensitive placement.

## 3. Architect view

### Tiering (defence in depth through layout)

| Tier | Holds | Route out | Why separate |
|------|-------|-----------|--------------|
| Public | ALB, NAT, (bastion: avoid, use SSM) | IGW | The only tier reachable from the internet |
| Private (app) | EC2, EKS nodes and pods, Lambda ENIs | NAT or endpoints | Reachable only through the ALB, but can reach out |
| Isolated (data) | RDS, ElastiCache | none | Even a misconfigured SG can't expose it to the internet |

### Sizing strategy
- **Big private subnets** (/20 or larger): EKS pods and Lambda ENIs consume IPs.
- **Small public and data subnets** (/24): only a few ENIs live there.
- **Leave gaps** in the plan, because subnets can't be resized.
- **Align tiers on summarisable boundaries** (for example all data subnets in `10.10.64.0/23`). One NACL or firewall rule then covers a whole tier.

### 2 AZs or 3?
- **2 AZs:** the minimum for HA (ALB, RDS Multi-AZ, EKS). Lower cost: fewer NATs and endpoint ENIs. Losing one AZ leaves **50%** of capacity.
- **3 AZs:** the production default. Losing one AZ leaves **66%**. Quorum systems (etcd, Kafka, ZooKeeper, OpenSearch masters) need an odd number.
- **Static stability:** pre-provision enough capacity in every AZ that losing one needs **no** control-plane actions (no scaling, no re-routing) to recover.

### Other subnet consumers to plan for
- **Interface endpoints:** one ENI per subnet you select.
- **Lambda in a VPC:** Hyperplane ENIs, shared per subnet and SG combination.
- **EKS:** control-plane ENIs in your subnets. Nodes plus pods use one IP each without prefix delegation.
- **Shared subnets (RAM):** participant accounts launch into the owner's subnets.

## 4. What we built and why

```text
10.10.0.0/16
├── public   10.10.0.0/24   (2a)   10.10.1.0/24   (2b)    ALB, NAT
├── private  10.10.16.0/20  (2a)   10.10.32.0/20  (2b)    EKS nodes and pods
├── data     10.10.64.0/24  (2a)   10.10.65.0/24  (2b)    RDS
└── gaps left for a third AZ and future tiers
```
- **2 AZs** in dev to halve NAT and endpoint cost. Adding a third AZ is a one-line change per tier.
- **Terraform `for_each` keyed by AZ name**, not `count`. Removing one AZ never renumbers and **replaces** the other subnets.
- **Auto-assign public IP only on the public tier.** In production it's often off, and EIPs are attached where needed (Security Hub EC2.15).

## 5. Pitfalls
- Subnets too small for EKS or Lambda, so IP exhaustion and pods stuck `Pending`.
- Assuming `ap-southeast-2a` is the same physical AZ in another account.
- ALB subnets smaller than /27 or with too few free IPs, so ALB creation or scaling fails.
- Subnets with no explicit route table association inherit whatever the main route table becomes.
- Chatty cross-AZ traffic adds up to large data transfer bills.

## 6. Interview questions

### Fundamentals
**Q: What makes a subnet public?**
Its route table has `0.0.0.0/0 → IGW`. To be reachable, the instance also needs a public IP or EIP, and the SG and NACL must allow the traffic.

**Q: How many IPs does AWS reserve per subnet?**
Five: network address, +1 VPC router, +2 DNS, +3 reserved, and the broadcast address.

**Q: Can a subnet span AZs, or be resized?**
Neither. Subnets are zonal, and their IPv4 CIDR is immutable.

### Scenario and design
**Q: Lay out subnets for a 3-tier app plus EKS.**
- Three tiers × three AZs.
- Public /24s for the ALB and NAT. Large private /19 or /20s for nodes and pods. Isolated /24s for databases.
- Gaps between tiers.
- EKS tags on public and private subnets.
- A DB subnet group across the data subnets.
- A route table per tier, and per AZ for private.

**Q: Your EKS pods are stuck Pending with "failed to assign an IP address". Fixes?**
- **Short term:** enable **prefix delegation**, or tune `WARM_IP_TARGET` so nodes hold fewer spare IPs.
- **Medium term:** add a secondary CIDR (`100.64.0.0/10`) with **custom networking**.
- **Long term:** IPv6.
- Check the `AvailableIpAddressCount` of the subnets.

**Q: Why put databases in a separate isolated tier when SGs already restrict them?**
Defence in depth. With no route to the internet, a mistake in an SG or NACL can't expose the database. It also makes compliance scope (PCI) and auditing clearer.

### Architect deep-dive
**Q: 2 AZs vs 3 for production?**
Use 3. Losing one AZ leaves 66% of capacity instead of 50%, quorum systems need it, and it's the AWS reference design. Use 2 only for cost-sensitive non-prod. Design for static stability either way.

**Q: How do you reduce cross-AZ data transfer cost?**
- Use AZ-aware routing: topology-aware routing in Kubernetes, ALB with cross-zone settings, same-AZ endpoints and NAT.
- Put a NAT per AZ.
- Keep chatty services co-located.
- Watch it with Cost Explorer and Flow Logs.

**Q: When do you use AZ IDs?**
For anything that spans accounts: shared subnets, PrivateLink consumers matching provider AZs, latency-sensitive placement, and capacity reservations.

## 7. Cheat sheet
- One AZ, immutable IPv4 CIDR, /28–/16, 5 reserved IPs.
- Public, private and isolated are defined by **routes**, not by a flag.
- One route table and one NACL per subnet. Default to the main route table and default NACL if not associated.
- ALB: ≥2 AZs, /27+, 8 free IPs. RDS: subnet group across ≥2 AZs.
- Big private subnets for EKS. Leave gaps. Summarisable tier boundaries.
- AZ name is per account. AZ ID is global.
- Cross-AZ traffic costs ~USD 0.01/GB each way.
