# 2.7 Network Validation and Troubleshooting: Revision Notes

> How to **prove** a VPC behaves as designed, and how to debug it when it doesn't. This is a favourite area for scenario questions in interviews.

---

## 1. The tooling in one minute

| Tool | What it does | When to use it |
|------|--------------|----------------|
| **Reachability Analyzer** | Analyses **configuration** (routes, SGs, NACLs, gateways) between a source and a destination. It sends no packets and names the blocking component | "Why can't A reach B?" and proving intended paths |
| **Network Access Analyzer** | Finds **unintended** paths against scopes you define, for example "anything reachable from an IGW into the data tier" | Continuous isolation and compliance checks |
| **VPC Flow Logs** | Metadata per flow: 5-tuple, bytes, `ACCEPT` / `REJECT`, at ENI, subnet or VPC level | What actually happened, NACL debugging, top talkers |
| **Traffic Mirroring** | Full packet copies to an IDS or analysis target | Deep inspection, forensics |
| **CloudWatch NAT metrics** | `ErrorPortAllocation`, `PacketsDropCount`, `ActiveConnectionCount` | NAT health and port exhaustion |
| **SSM Session Manager** | A shell with **no SSH, no port 22, no bastion**. The agent connects outbound on 443 | Testing from inside private subnets |
| **EC2 console output and serial console** | Boot logs and an interactive console without the network | Instances with no connectivity |

Flow log tell-tales:
- A `REJECT` on the **request** points at the SG or NACL.
- An `ACCEPT` on the request with a `REJECT` on the **reply** almost always means a NACL missing the ephemeral-port return rule.

## 2. What we tested and why

Three temporary `t3.micro` instances, one per tier, each with the **real tier SG**:
- **public:** `alb-sg`, so it acts as the ALB.
- **private:** `app-sg`, in AZ b, so its traffic crosses to AZ a.
- **data:** `db-sg`.

Each runs a tiny HTTP server on its tier port. Access was through SSM only. All of it is torn down after testing.

| # | Test | Expected | What it proves |
|---|------|----------|----------------|
| T1 | laptop → public:80 | works | IGW + public route + public IP + `alb-sg` + public NACL |
| T2 | public IPs | only on public | `map_public_ip_on_launch` is set only on the public tier |
| T3 | laptop → public:8080 | timeout | SG least privilege |
| T4 | public → internet | its own public IP | IGW 1:1 NAT |
| T5 | public (`alb-sg`) → private:8080 | works | SG chain `alb-sg → app-sg` |
| T6 | public → data:5432 | **timeout** | `db-sg` and the data NACL both block non-app sources |
| T7 | private → internet | the **NAT EIP** | Private route → NAT → IGW, including cross-AZ (b → a) |
| T8 | private → data:5432 | works | SG chain `app-sg → db-sg` + data NACL return rule |
| T9 | private → S3, `sts get-caller-identity` | lists buckets, assumed-role ARN | Instance role credentials through IMDS. No keys on disk |
| T10 | IMDSv1 request | HTTP 401 | IMDSv2 enforced |
| T11 | SSM to the data instance | `TargetNotConnected` | The data tier has **no egress at all** |
| T12* | private → internet with the NAT off | timeout | No hidden egress path |
| T13* | private → S3 with the NAT off | works | The S3 **gateway endpoint** carries the traffic |
| T14* | DNS for `ssm.<region>.amazonaws.com` | `10.10.x.x` | Interface endpoint private DNS |

*T12–T14 are Phase B: NAT off, interface endpoints on.

## 3. Traffic paths (be able to draw these)

**Private → internet:**
`10.10.32.x` → `private-rt-2b` (`0.0.0.0/0 → nat`) → NAT in `public-2a` (source rewritten to the NAT's private IP) → `public-rt` (`0.0.0.0/0 → igw`) → IGW (NAT private IP → EIP) → internet.
Replies come back the same way. The private NACL allows the inbound 1024-65535 replies.

**Private → S3:**
The private route table has `pl-s3 → vpce` (more specific than `/0`), so the traffic goes straight to S3. It never touches the NAT, costs nothing extra, and works with the NAT off.

**Private → SSM (fully private):**
DNS resolves to the endpoint ENI IP. The local route takes the traffic there, `vpce-sg` allows 443 from the VPC, and PrivateLink carries it to SSM.

**Internet → public instance:**
IGW (public IP → private IP) → `public-rt` → public NACL (80 in) → `alb-sg` (80 in) → instance.
The reply is allowed by the SG automatically (stateful). The NACL allows all outbound.

**Why public → data fails:**
Routing **allows** it, because every subnet shares the local route. Two **independent** layers block it: `db-sg` allows only `app-sg`, and the data NACL allows only the private CIDRs. The packets are dropped, so the client sees a timeout.

## 4. Troubleshooting playbooks

**"Can't reach the instance from the internet"**
1. Public IP or EIP present?
2. `0.0.0.0/0 → igw` on the subnet's route table?
3. IGW attached?
4. SG allows the port inbound?
5. NACL allows the port in **and** 1024-65535 out?
6. OS firewall open, and the service listening on `0.0.0.0` (not only `127.0.0.1`)?
7. Run Reachability Analyzer from the IGW to the ENI.

**"Private instance can't reach the internet"**
1. `0.0.0.0/0 → nat` present, and not a blackhole?
2. NAT `available`, and in a **public** subnet?
3. `0.0.0.0/0 → igw` on the NAT subnet's route table?
4. NACLs on both subnets allow it, including the ephemeral ports?
5. SG egress open?
6. DNS resolving? (`enableDnsSupport`)
7. NAT `ErrorPortAllocation` above zero?

**"Can't SSM into an instance"**
1. Instance profile has `AmazonSSMManagedInstanceCore`?
2. Is there an outbound path to `ssm`, `ssmmessages` and `ec2messages` on 443, through NAT or endpoints?
3. If using endpoints: does the endpoint SG allow 443, and is private DNS on?
4. Is the agent running? Is IMDS reachable?
5. Session Manager plugin installed on the client?

**"App → DB hangs"**
1. Timeout or refused?
2. If timeout: check the SG chain, then the **data NACL outbound ephemeral** rule and the app NACL inbound ephemeral rule. Look for a Flow Logs REJECT on the reply.
3. If refused: the DB isn't listening, or it's the wrong port.

## 5. Architect view
- **Validate continuously, not once:**
  - **Network Access Analyzer:** scheduled scopes that fail if any IGW-to-data path appears.
  - **Config rules:** no `0.0.0.0/0` SSH, default SG closed, no auto-assign public IP in private subnets.
  - **Security Hub controls.**
- **Test the infrastructure in CI:** `terraform plan` checks with policy-as-code (OPA/Conftest, Checkov, tfsec), then **Terratest** or ephemeral environments that run a connectivity matrix and destroy themselves. That is what this step does, by hand.
- **Flow Logs at the organisation level:** central S3 in a log archive account, Athena or OpenSearch for queries, and alerts on REJECT spikes or unexpected destinations.
- **Remove access paths instead of guarding them:** SSM instead of bastions, IMDSv2, no public IPs on workloads, endpoints instead of NAT where it makes sense.

## 6. Interview questions

### Fundamentals
**Q: How do you get a shell on a private instance with no bastion?**
SSM Session Manager.
- The instance role needs `AmazonSSMManagedInstanceCore`.
- The agent needs an outbound 443 path (NAT or the `ssm`, `ssmmessages` and `ec2messages` endpoints).
- No inbound ports and no keys. Sessions are authorised by IAM and logged to CloudWatch or S3.

**Q: How does an EC2 instance get AWS credentials?**
- The instance profile attaches a role.
- The SDK fetches temporary STS credentials from IMDS (`169.254.169.254`). With IMDSv2 it first gets a token with a PUT request.
- The credentials auto-rotate, and nothing is stored on disk.

**Q: Why enforce IMDSv2?**
IMDSv1 answers any plain GET request, so an SSRF bug can leak the role's credentials. IMDSv2 needs a PUT for a session token (with a hop limit), which typical SSRF can't do. This is Security Hub control EC2.8.

**Q: Timeout vs refused?**
A timeout means packets were dropped (SG, NACL or route). Refused means a TCP RST came back: the host was reached, but nothing listens on that port.

### Scenario and design
**Q: How did you prove private instances aren't exposed to the internet?**
- They have no public IP.
- Their route tables have no route to the IGW.
- `app-sg` only accepts traffic from `alb-sg`.
- Their outbound source IP is the NAT EIP.
- The data tier can't even reach SSM.
- For continuous proof, add Network Access Analyzer scopes.

**Q: Reachability Analyzer says the path is fine, but traffic still fails. Why?**
It only checks configuration. Look at the OS firewall, the service bind address, TLS or SNI issues, the application itself, DNS, or MTU (Path MTU Discovery blocked because ICMP is denied). Flow Logs show what actually happened.

**Q: How do you find which workload is driving NAT cost?**
Flow Logs on the NAT ENI, queried in Athena: group by source IP and destination, sum the bytes. Map the source IPs to ENIs and workloads, then move AWS-service traffic to endpoints.

### Architect deep-dive
**Q: Design network compliance monitoring for a regulated organisation.**
- **Prevent:** SCPs and VPC Block Public Access.
- **Detect:**
  - Config conformance packs and Security Hub (CIS / FSBP).
  - Network Access Analyzer scopes.
  - Centralised Flow Logs with alerting.
  - GuardDuty for threat detection.
- **Respond:** EventBridge triggers automated remediation, such as reverting SG changes.
- **Evidence:** AWS Audit Manager.

**Q: How do you test network changes safely before production?**
- Policy-as-code on the `terraform plan`.
- Deploy to an identical lower environment, run an automated connectivity matrix (as in this step), and use Reachability Analyzer for critical paths.
- Promote through the pipeline, with a quick rollback through IaC.

## 7. Cheat sheet
- Reachability Analyzer = config proof (no packets). Network Access Analyzer = find unintended paths. Flow Logs = what happened. Traffic Mirroring = packets.
- An ACCEPT on the request with a REJECT on the reply points at a NACL missing its ephemeral return rule.
- Test matrix: one instance per tier with the **real** SGs. Positive and negative tests.
- SSM instead of SSH: role + outbound 443 (NAT or the 3 endpoints). IMDSv2 required.
- Timeout = dropped. Refused = nothing listening.
- Validate continuously: Network Access Analyzer, Config, Security Hub, policy-as-code in CI.
