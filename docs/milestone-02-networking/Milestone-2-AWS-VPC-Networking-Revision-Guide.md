# Milestone 2 --- AWS VPC Networking, Routing and Security

## Architecture and interview revision guide

**Project:** Enterprise AWS Cloud-Native Platform\
**Region used in the lab:** `ap-southeast-2` (Sydney)\
**VPC CIDR used in the lab:** `10.0.0.0/16`\
**Availability Zones:** Two\
**Implementation:** Terraform

> This guide covers the networking components used or discussed in
> Milestone 2, explains how they work together, and adds
> architecture-level design considerations. Exact subnet CIDRs and
> resource counts should be checked against your Terraform code and AWS
> account; examples below are illustrative where explicitly stated.

------------------------------------------------------------------------

# 1. Milestone 2 objective

The objective was to create an isolated, structured AWS network that can
host future workloads such as EC2 instances, load balancers and Amazon
EKS.

The network was designed with:

-   One Virtual Private Cloud (VPC).
-   A non-overlapping IPv4 CIDR range.
-   Two Availability Zones (AZs) for resilience.
-   Public and private subnets in each AZ.
-   An Internet Gateway (IGW) for public internet connectivity.
-   Route tables to control traffic paths.
-   A NAT Gateway for outbound IPv4 internet access from private subnets
    (created for the exercise, then deleted to control cost).
-   Security Groups and Network ACLs for traffic filtering.
-   VPC Endpoints for private connectivity to supported AWS services.

The important architecture principle is that **network segmentation,
routing and traffic authorization are separate concerns**:

-   Subnets segment the address space.
-   Route tables determine the next hop for traffic.
-   Security Groups and Network ACLs filter traffic.
-   Gateways and endpoints provide connectivity paths.

## 1.1 Conceptual architecture

The following is a conceptual two-AZ design. It is not a claim that
every component remained deployed after the lab cleanup.

``` mermaid
flowchart TB
    Internet((Public Internet))
    IGW[Internet Gateway]

    subgraph VPC["VPC: 10.0.0.0/16"]
      subgraph AZA["Availability Zone A"]
        PubA["Public Subnet A"]
        NatA["NAT Gateway A (when deployed)"]
        PrivA["Private Subnet A"]
      end
      subgraph AZB["Availability Zone B"]
        PubB["Public Subnet B"]
        NatB["NAT Gateway B (production HA option)"]
        PrivB["Private Subnet B"]
      end
      S3EP["S3 Gateway Endpoint"]
      IFEP["Interface VPC Endpoints"]
    end

    Internet <--> IGW
    IGW <--> PubA
    IGW <--> PubB
    PubA --> NatA
    NatA --> PrivA
    PubB --> NatB
    NatB --> PrivB
    PrivA --> S3EP
    PrivB --> S3EP
    PrivA --> IFEP
    PrivB --> IFEP
```

A public subnet has a route to an Internet Gateway. A private subnet
does not have a direct route to the Internet Gateway. It may use a NAT
Gateway for outbound internet access, or VPC Endpoints for private
access to supported AWS services.

------------------------------------------------------------------------

# 2. Amazon VPC --- Virtual Private Cloud

An Amazon VPC is a logically isolated virtual network dedicated to your
AWS account in a selected AWS Region.

You control important network configuration, including:

-   IPv4 and optionally IPv6 address ranges.
-   Subnets and Availability Zone placement.
-   Route tables.
-   Internet and NAT gateways.
-   Security Groups and Network ACLs.
-   VPC endpoints.
-   DNS settings and flow logs.

A VPC is regional, not tied to one Availability Zone. Subnets are
AZ-specific.

### Why did we create a VPC?

We need a controlled network boundary for our application platform. It
allows us to separate internet-facing resources from internal
application workloads and define how those workloads communicate.

### Important VPC characteristics

-   A VPC spans all Availability Zones in one Region.
-   A subnet exists in exactly one Availability Zone.
-   A VPC has an automatically created `local` route in its route
    tables.
-   A VPC can have multiple IPv4 CIDR blocks and, where configured, IPv6
    CIDR blocks.
-   VPCs do not automatically communicate with one another. Connectivity
    requires an explicit design such as VPC Peering, Transit Gateway,
    VPN or Direct Connect.

------------------------------------------------------------------------

# 3. CIDR --- Classless Inter-Domain Routing

CIDR describes an IP address range using an address and a prefix length.

Example:

``` text
10.0.0.0/16
```

-   `10.0.0.0` is the network address.
-   `/16` means the first 16 bits identify the network.
-   The remaining 16 bits are available for host addresses.

A smaller prefix number represents a larger address range. For example,
`/16` contains more addresses than `/24`.

## 3.1 Useful CIDR examples

  CIDR               Total IPv4 addresses Typical use
  ---------------- ---------------------- --------------------------------
  `10.0.0.0/16`                    65,536 VPC address range
  `10.0.1.0/24`                       256 Subnet
  `10.0.2.0/24`                       256 Another subnet
  `10.0.11.0/24`                      256 Private subnet example
  `10.0.12.0/24`                      256 Another private subnet example
  `10.0.0.0/20`                     4,096 Larger subnet block

AWS reserves five IPv4 addresses in every IPv4 subnet: 1. Network
address. 2. VPC router address. 3. DNS address. 4. Reserved for future
use. 5. Broadcast address (AWS reserves it even though VPC does not
support broadcast in the traditional way).

Therefore, a `/24` subnet has 251 usable IPv4 addresses, not 256.

## 3.2 Example subnet allocation

For a VPC with CIDR `10.0.0.0/16`, a possible allocation is:

  -----------------------------------------------------------------------
  Subnet            CIDR              AZ                Purpose
  ----------------- ----------------- ----------------- -----------------
  Public A          `10.0.1.0/24`     AZ A              Internet-facing
                                                        resources and NAT
                                                        Gateway

  Public B          `10.0.2.0/24`     AZ B              Internet-facing
                                                        resources and NAT
                                                        Gateway

  Private A         `10.0.11.0/24`    AZ A              Application / EKS
                                                        workloads

  Private B         `10.0.12.0/24`    AZ B              Application / EKS
                                                        workloads
  -----------------------------------------------------------------------

These are example ranges. Use the actual CIDRs from your Terraform
configuration when documenting the deployed environment.

## 3.3 CIDR design principles for architects

-   Plan for growth: avoid allocating a VPC so small that future
    subnets, EKS pods or services cannot fit.
-   Avoid overlap with on-premises, partner, VPN and other VPC address
    ranges. Overlap complicates or prevents routing between networks.
-   Keep an IP address management (IPAM) plan for multiple VPCs and
    accounts.
-   Reserve address space for future environments and services.
-   Consider EKS networking: VPC CNI commonly assigns VPC addresses to
    Pods, so pod density and subnet IP capacity matter. Prefix
    delegation and custom networking can change the capacity model.
-   Use separate CIDR blocks for separate environments where that
    supports isolation and routing.

------------------------------------------------------------------------

# 4. Availability Zones and subnet placement

An Availability Zone is an isolated location within an AWS Region,
consisting of one or more data centers with independent power,
networking and connectivity.

A subnet is created in one AZ only. To make an application resilient to
an AZ-level failure, deploy its components across multiple AZs.

### Why did we use two AZs?

If application capacity is deployed in only one AZ, an outage in that AZ
can make the application unavailable. Spreading workloads across two or
more AZs improves availability, assuming the application and its
dependencies are also designed for failure.

### Architecture considerations

-   Use at least two AZs for production workloads where the service
    supports it.
-   Spread EKS worker nodes and application replicas across AZs.
-   Place an Application Load Balancer across multiple AZ subnets.
-   Avoid a single NAT Gateway becoming a cross-AZ dependency for all
    private subnets.
-   AZ names such as `ap-southeast-2a` can map to different physical
    zones in different AWS accounts. For multi-account designs, compare
    AZ IDs when consistent physical-zone mapping matters.

------------------------------------------------------------------------

# 5. Public and private subnets

A subnet is a range of IP addresses within a VPC. A subnet is not
intrinsically public or private because of its name or the type of
resource placed in it. Its routing configuration determines whether it
has a route to an Internet Gateway.

## 5.1 Public subnet

A subnet is commonly described as public when its associated route table
has a route such as:

``` text
Destination: 0.0.0.0/0
Target:      Internet Gateway
```

Resources also need the appropriate public addressing and security
configuration to communicate directly with the internet.

Typical resources: - Internet-facing Application Load Balancer. -
Internet-facing Network Load Balancer, depending on design. - NAT
Gateway. - Bastion host, only where justified; managed access such as
Systems Manager is often preferable.

A route to an IGW alone does not make an EC2 instance reachable. It
generally also needs a public IPv4 address or Elastic IP, and its
Security Group and Network ACL must allow the traffic.

## 5.2 Private subnet

A private subnet does not have a direct route to an Internet Gateway.

Typical resources: - EC2 application servers. - EKS worker nodes. -
Internal services and databases. - Backend application components.

A private subnet can still communicate with: - Other VPC resources
through the `local` route. - AWS services through suitable VPC
Endpoints. - External IPv4 destinations through a NAT Gateway, if
configured. - Other networks through VPN, Transit Gateway or other
explicit connectivity.

**Important:** Private does not mean isolated from all networks. It
means there is no direct internet route through an IGW. Actual
reachability depends on all routing and security controls.

------------------------------------------------------------------------

# 6. Internet Gateway (IGW)

An Internet Gateway is a horizontally scaled, redundant and highly
available VPC component that enables communication between a VPC and the
internet.

### What did we use it for?

We attached an IGW to our VPC and used it as the default route target
for the public subnet route table.

Example route:

  Destination     Target
  --------------- ----------------
  `10.0.0.0/16`   `local`
  `0.0.0.0/0`     `igw-xxxxxxxx`

### How does internet connectivity work?

For a typical IPv4 EC2 instance in a public subnet:

1.  The subnet route table sends internet-bound traffic to the IGW.
2.  The instance has a public IPv4 address or Elastic IP.
3.  The IGW performs the required one-to-one public/private IPv4 address
    mapping.
4.  Security Groups and Network ACLs must permit the traffic.
5.  Return traffic follows the corresponding network path.

### Key points

-   An IGW is attached to a VPC, not directly to a subnet.
-   The subnet route table references the IGW.
-   The IGW itself does not act as a firewall.
-   Security Groups and NACLs still control traffic.
-   The IGW is not a NAT Gateway.
-   An IPv6 design uses IPv6 routes and address assignment; it is not
    the same as IPv4 public address mapping.

------------------------------------------------------------------------

# 7. Route Tables

A route table contains rules that determine where network traffic from
associated subnets is directed.

A route consists mainly of: - Destination: the IP range the route
matches. - Target: the next hop, such as `local`, IGW, NAT Gateway, VPC
Endpoint, Transit Gateway or VPN gateway.

Every subnet is associated with exactly one route table at a time. If no
explicit association is configured, the subnet uses the VPC's main route
table.

## 7.1 The local route

When a VPC is created, AWS automatically creates a route for the VPC's
CIDR:

  Destination     Target
  --------------- ---------
  `10.0.0.0/16`   `local`

This enables communication between resources using addresses within the
VPC CIDR, subject to Security Groups and NACLs.

## 7.2 Public route table

Example:

  -----------------------------------------------------------------------
  Destination             Target                  Meaning
  ----------------------- ----------------------- -----------------------
  `10.0.0.0/16`           `local`                 Route VPC-local traffic
                                                  internally

  `0.0.0.0/0`             Internet Gateway        Route other IPv4
                                                  destinations to the IGW
  -----------------------------------------------------------------------

The public subnets are associated with this route table.

## 7.3 Private route table with NAT

Example:

  Destination     Target        Meaning
  --------------- ------------- ------------------------------------------
  `10.0.0.0/16`   `local`       Route VPC-local traffic internally
  `0.0.0.0/0`     NAT Gateway   Send other IPv4 destinations through NAT

Private subnets are associated with this route table.

## 7.4 Private route table without NAT

After deleting the NAT Gateway, the default route to that NAT Gateway
must also be removed or replaced. Otherwise it points to a target that
no longer exists and can become a blackhole route.

The private route table can retain: - The `local` route. - More-specific
routes to VPC Endpoints or other connected networks, as required.

Without a NAT route, private workloads cannot use that NAT path to reach
arbitrary public IPv4 destinations. They may still reach AWS services
through VPC Endpoints.

## 7.5 How AWS chooses a route

AWS uses longest-prefix match: among matching routes, the most specific
destination prefix is preferred.

Example: - `0.0.0.0/0` routes general IPv4 traffic to NAT. - A
more-specific S3 managed prefix-list route can send S3 traffic to an S3
Gateway Endpoint.

The more-specific S3 route wins for matching S3 destination addresses.

If routes have the same prefix length, AWS route priority rules apply;
do not assume arbitrary ordering.

## 7.6 Main vs custom route tables

-   Main route table: the VPC's default route table, used by subnets
    without an explicit association.
-   Custom route table: created for a particular routing purpose and
    explicitly associated with one or more subnets.

Architectural best practice: explicitly associate subnets with
intentionally designed route tables rather than relying on a permissive
main route table by accident.

------------------------------------------------------------------------

# 8. NAT Gateway

A NAT Gateway enables resources in private subnets to initiate
connections to external IPv4 destinations while preventing those
external destinations from initiating unsolicited connections back
through the NAT Gateway.

### Why did we create one?

Private EC2 instances or EKS nodes may need outbound access for: -
Downloading operating system packages. - Pulling container images from
public registries. - Calling external APIs. - Downloading software
dependencies.

A private subnet's default route can point to a NAT Gateway in a public
subnet.

### Traffic flow

1.  A private instance sends traffic to an external IPv4 destination.
2.  Its subnet route table matches `0.0.0.0/0` and sends traffic to the
    NAT Gateway.
3.  The NAT Gateway translates the source address to its public address.
4.  The public subnet's route table sends the traffic to the IGW.
5.  Response traffic returns through the NAT Gateway and is translated
    back to the private instance.

### NAT Gateway requirements

For a public NAT Gateway: - It is created in a public subnet. - It is
associated with an Elastic IP address. - The public subnet route table
needs a route to the IGW. - The private subnet route table needs a route
to the NAT Gateway.

### NAT Gateway is not an inbound access mechanism

A NAT Gateway does not allow arbitrary internet hosts to initiate
inbound connections to private instances. It supports connections
initiated from the private side and the associated response traffic.

### Cost and availability trade-offs

NAT Gateways incur hourly charges and data processing charges. Cross-AZ
data transfer can add cost.

**Learning environment:** We created the NAT Gateway to understand the
traffic path, then deleted it and its Elastic IP to avoid ongoing cost.

**Production recommendation:** For high availability, commonly deploy
one NAT Gateway per AZ and route each AZ's private subnets through the
NAT Gateway in the same AZ. This avoids dependence on one AZ and reduces
cross-AZ traffic. This design costs more.

Other options include: - VPC Endpoints for supported AWS services. -
Centralized egress through a network/security VPC. - NAT instances in
specialized scenarios, with additional operational responsibility. -
IPv6 egress using an egress-only Internet Gateway where appropriate.

------------------------------------------------------------------------

# 9. Elastic IP (EIP)

An Elastic IP is a static public IPv4 address allocated to your AWS
account.

### Why was it associated with the NAT Gateway?

A public NAT Gateway needs a public address for translating private
source addresses when sending traffic to IPv4 internet destinations. The
EIP provides that stable public address.

### Important considerations

-   An EIP is regional.
-   It can be associated with supported resources such as a NAT Gateway
    or EC2 instance.
-   Public IPv4 addresses can incur charges, including when allocated
    but not associated, subject to AWS pricing rules.
-   Deleting a NAT Gateway does not necessarily release its EIP. Release
    it separately if it is no longer required.
-   Do not hard-code an EIP as an application identity or assume it is a
    substitute for DNS.

------------------------------------------------------------------------

# 10. Security Groups (SG)

A Security Group is a stateful virtual firewall associated with network
interfaces of supported resources.

It controls: - Inbound traffic to the resource. - Outbound traffic from
the resource.

### Example: application behind an ALB

Imagine: - An Application Load Balancer listens on HTTPS port 443. - An
EC2 application server listens on port 8080. - The application server is
in a private subnet.

A good SG design is:

**ALB Security Group** - Inbound TCP 443 from approved client CIDRs (or
`0.0.0.0/0` if the application is intentionally public). - Outbound TCP
8080 to the application Security Group.

**Application Security Group** - Inbound TCP 8080 from the ALB Security
Group. - No inbound SSH rule unless there is a specific, approved
requirement. - Outbound access limited to application dependencies where
practical.

This is better than allowing port 8080 from `0.0.0.0/0`.

### Security Group characteristics

-   Stateful: response traffic for an allowed connection is
    automatically permitted.
-   Supports allow rules, not explicit deny rules.
-   Rules from all associated Security Groups are aggregated.
-   Rules can reference another Security Group where supported, reducing
    reliance on changing IP addresses.
-   SGs are applied at the network interface/resource level, not as
    subnet-wide filters.

### Architect-level practices

-   Use separate SGs for distinct tiers and trust boundaries.
-   Reference source SGs for tier-to-tier access where appropriate.
-   Avoid broad inbound rules such as all ports from `0.0.0.0/0`.
-   Review outbound rules; the default SG outbound policy is permissive.
-   For VPC interface endpoints, configure an endpoint SG to allow
    required inbound traffic (commonly TCP 443) from client SGs.
-   Remember that SGs are not a replacement for application
    authentication and authorization.

------------------------------------------------------------------------

# 11. Network ACL (NACL)

A Network ACL is a stateless traffic filter associated with a subnet.

It can allow or deny traffic based on protocol, port range and
source/destination CIDR.

### NACL characteristics

-   Applies at subnet boundaries.
-   Stateless: inbound and outbound traffic are evaluated independently.
-   Supports both allow and deny rules.
-   Rules are evaluated in ascending rule-number order; the first
    matching rule is applied.
-   Each subnet is associated with one NACL at a time.
-   The default NACL allows all inbound and outbound traffic.
-   A custom NACL starts with no allow rules, so traffic is denied
    unless explicitly allowed.

### Why statelessness matters

Suppose a client connects to a server on TCP port 443.

The inbound request may be destined for port 443, but the response
traffic is destined for the client's ephemeral source port. The NACL
must allow both directions, including the relevant ephemeral port range.

A common operational mistake is allowing inbound TCP 443 but forgetting
outbound ephemeral ports. The connection then fails even though the
inbound rule appears correct.

### NACL vs Security Group

  -----------------------------------------------------------------------
  Feature                 Security Group          Network ACL
  ----------------------- ----------------------- -----------------------
  Scope                   Network interface /     Subnet
                          resource                

  Stateful?               Yes                     No

  Allow rules             Yes                     Yes

  Deny rules              No                      Yes

  Evaluation              All applicable rules    Lowest rule number
                          are considered          first; first match wins

  Return traffic          Automatically allowed   Must be allowed by
                                                  opposite-direction
                                                  rules

  Typical use             Fine-grained workload   Subnet-level guardrails
                          access                  and explicit deny
                                                  controls
  -----------------------------------------------------------------------

### Practical design guidance

Use Security Groups as the primary workload-level control. Use NACLs
when you need subnet-level controls, such as explicit deny rules or an
additional boundary. Avoid unnecessarily complex NACLs that make
troubleshooting difficult.

------------------------------------------------------------------------

# 12. VPC Endpoints

A VPC Endpoint provides private connectivity from a VPC to supported AWS
services or endpoint services without requiring the traffic to traverse
the public internet.

This is especially useful after removing the NAT Gateway.

VPC Endpoints are broadly divided into Gateway Endpoints and Interface
Endpoints. Gateway Load Balancer endpoints are another endpoint type
used in network virtual appliance architectures.

## 12.1 Gateway Endpoint

Gateway Endpoints support: - Amazon S3. - DynamoDB.

Characteristics: - Configured for selected route tables. - AWS adds a
route using a managed prefix list as the destination and the endpoint as
the target. - No endpoint ENI is created in your subnet. - No hourly
endpoint charge for the Gateway Endpoint itself. - The S3/DynamoDB
service still has its normal service charges and data transfer
considerations. - Endpoint policies can restrict which resources/actions
are accessible through the endpoint. - Bucket/resource policies and IAM
policies still apply.

### S3 example

Without a Gateway Endpoint, a private workload may need NAT or another
egress path to reach S3.

With an S3 Gateway Endpoint: 1. The workload sends a request to S3. 2.
The route table matches the S3 managed prefix list route. 3. Traffic is
routed to the Gateway Endpoint. 4. IAM, bucket policy and endpoint
policy determine whether the request is authorized.

The Gateway Endpoint does not make the S3 bucket public and does not
bypass IAM or bucket policies.

## 12.2 Interface Endpoint

Interface Endpoints use AWS PrivateLink. AWS creates one or more
endpoint network interfaces (ENIs) with private IP addresses in selected
subnets.

Examples of services with interface endpoints include: - Amazon ECR
API. - Amazon ECR Docker registry. - AWS Systems Manager. - AWS Secrets
Manager. - AWS STS. - Amazon CloudWatch Logs. - AWS KMS.

Characteristics: - Uses private IP addresses in your VPC. - Has a
Security Group controlling traffic to the endpoint ENIs. - Supports
private DNS when configured and supported by the service. - Usually
incurs hourly and data processing charges. - Can be deployed in multiple
AZs for availability. - Endpoint policies are supported by many, but not
all, services; check the service-specific documentation.

### ECR example for private EC2/EKS workloads

For private nodes to pull images from private Amazon ECR without NAT,
the typical endpoint configuration includes:

1.  `com.amazonaws.<region>.ecr.api` --- ECR API operations.
2.  `com.amazonaws.<region>.ecr.dkr` --- Docker Registry API operations.
3.  S3 Gateway Endpoint --- ECR image layers are stored in S3 and are
    downloaded from S3.

Also ensure: - VPC DNS support and DNS hostnames are configured as
required. - Private DNS is enabled for the interface endpoints where
appropriate. - Endpoint Security Groups allow TCP 443 from the
client/node Security Group. - IAM permissions allow the node or workload
to retrieve the ECR authorization token and image layers. - ECR
repository policies, if used, permit the access. - The endpoints are
created in the same Region as the relevant service endpoint. - Any other
dependencies (for example, logging, STS, secrets or external registries)
have their own connectivity path.

**Important:** VPC Endpoints do not provide general internet access.
They provide connectivity only to the supported endpoint service.

## 12.3 Gateway vs Interface Endpoint

  -----------------------------------------------------------------------
  Feature                 Gateway Endpoint        Interface Endpoint
  ----------------------- ----------------------- -----------------------
  Main technology         Route-table target      AWS PrivateLink / ENIs

  Supported examples      S3, DynamoDB            ECR, SSM, STS, Secrets
                                                  Manager, CloudWatch
                                                  Logs

  Route table update      Yes                     Usually normal VPC
                                                  routing to endpoint ENI
                                                  IPs; private DNS
                                                  commonly directs
                                                  clients

  ENI in subnet           No                      Yes

  Endpoint Security Group No                      Yes

  Hourly endpoint charge  No                      Usually yes

  Typical use             Private S3/DynamoDB     Private access to many
                          access                  AWS APIs/services
  -----------------------------------------------------------------------

------------------------------------------------------------------------

# 13. DNS in a VPC

DNS translates service names into IP addresses. AWS VPC DNS settings are
important for private service discovery and VPC Endpoints.

Two VPC attributes to know:

-   `enableDnsSupport`: enables DNS resolution through the
    Amazon-provided DNS server.
-   `enableDnsHostnames`: enables DNS hostnames for instances with
    public IP addresses and is commonly required for private DNS
    behavior with interface endpoints.

### Why does DNS matter for VPC Endpoints?

With private DNS enabled on an interface endpoint, a standard AWS
service hostname can resolve to private endpoint IP addresses from
inside the VPC. Applications can continue using the normal service
hostname rather than being configured with endpoint-specific DNS names.

For hybrid or custom DNS environments, understand Route 53 Resolver
inbound and outbound endpoints and forwarding rules.

------------------------------------------------------------------------

# 14. IPv4 and IPv6 considerations

Our lab primarily focused on IPv4.

Important distinctions: - `0.0.0.0/0` is the IPv4 default route. -
`::/0` is the IPv6 default route. - An Internet Gateway can support
internet connectivity for appropriately configured IPv4 and IPv6
resources. - An egress-only Internet Gateway provides outbound-only IPv6
internet access for instances in private subnets. - NAT Gateway is
commonly used for outbound IPv4 connectivity; it is not the standard
mechanism for IPv6 egress. - Dual-stack architectures must design IPv4
and IPv6 routing and security independently.

Do not assume that removing an IPv4 NAT Gateway removes every possible
internet path if IPv6 is enabled.

------------------------------------------------------------------------

# 15. VPC Flow Logs and network troubleshooting

VPC Flow Logs capture metadata about IP traffic to and from network
interfaces, subnets or VPCs. They are useful for diagnosing connectivity
and security issues.

They can help answer: - Is traffic reaching the network interface? - Was
traffic accepted or rejected? - Which source and destination IPs/ports
were involved? - Is a Security Group or NACL likely blocking traffic?

Flow Logs do not capture packet payloads and are not a packet-level
network capture.

Other useful tools: - **Reachability Analyzer:** analyzes whether a path
is possible between supported network resources and can identify
blocking configuration. - **Network Access Analyzer:** helps identify
unintended network access paths against defined network access
requirements. - **CloudTrail:** records API activity, such as changes to
VPC, route table, SG and endpoint configurations. - **CloudWatch:** can
monitor relevant metrics and alarms, including NAT Gateway metrics. -
**VPC Flow Logs:** provide traffic metadata for investigation.

### A practical troubleshooting sequence

When an EC2 instance in a private subnet cannot reach an AWS service or
an external endpoint:

1.  Confirm the instance's subnet, IP address and AZ.
2.  Check the subnet's route table association.
3.  Check the matching route and its target state.
4.  Check whether NAT or the required VPC Endpoint exists.
5.  For an interface endpoint, verify endpoint ENI status, private DNS
    and endpoint SG.
6.  Check workload Security Group egress and endpoint/service Security
    Group ingress.
7.  Check NACL inbound and outbound rules, including ephemeral ports.
8.  Check DNS resolution from the instance.
9.  Check IAM permissions, endpoint policy and destination resource
    policy.
10. Use Flow Logs and Reachability Analyzer to narrow down the failure.

A network connection can succeed while an AWS API request still fails
due to IAM authorization. Network reachability and service authorization
are different layers.

------------------------------------------------------------------------

# 16. How the components work together --- end-to-end scenarios

## Scenario A: Internet user accesses an application on EC2

1.  DNS resolves the application hostname to the public load balancer.
2.  The load balancer is deployed in public subnets across AZs.
3.  The public subnet route table has a default route to the IGW.
4.  The load balancer Security Group permits inbound HTTPS from intended
    clients.
5.  Its outbound rules permit traffic to the application tier.
6.  The application instances are in private subnets.
7.  The application Security Group allows the application port only from
    the load balancer Security Group.
8.  Responses return through stateful Security Group behavior and the
    established network path.

## Scenario B: Private EC2 instance downloads a public package

With NAT configured: 1. EC2 sends an outbound request. 2. Private route
table sends `0.0.0.0/0` to NAT Gateway. 3. NAT Gateway uses its EIP and
public subnet route to reach the IGW. 4. The response returns through
NAT.

Without NAT: - This route is unavailable unless another egress path is
configured. - A VPC Endpoint only helps if the destination is a
supported AWS service and the required endpoint is configured. - A
public package repository generally needs an appropriate egress design,
such as NAT, a controlled proxy or an internal package mirror.

## Scenario C: Private EC2 instance accesses S3 without NAT

1.  EC2 resolves and connects to the S3 service.
2.  Its subnet route table has an S3 managed prefix-list route targeting
    the S3 Gateway Endpoint.
3.  Traffic reaches S3 over AWS private connectivity.
4.  IAM identity policy, bucket policy and endpoint policy are
    evaluated.
5.  No NAT Gateway is needed for this S3 access path.

## Scenario D: Private EKS node pulls an image from private ECR without NAT

1.  Node resolves ECR service names using VPC DNS/private DNS.
2.  ECR API requests use the ECR API interface endpoint.
3.  Registry requests use the ECR Docker interface endpoint.
4.  Image layers are downloaded from S3 through the S3 Gateway Endpoint.
5.  Endpoint SG, node SG, IAM permissions, repository policies and
    endpoint policies must all allow the required operations.

------------------------------------------------------------------------

# 17. Architecture-level design recommendations

These are the additional considerations expected in senior, lead and
architect-level discussions.

## 17.1 Network segmentation and trust zones

Separate resources by exposure and trust boundary: - Public edge:
internet-facing load balancers. - Private application tier: EC2/EKS
workloads. - Data tier: databases and stateful services with tightly
restricted ingress. - Management plane: controlled administration and
monitoring access.

Subnet separation alone is not a complete security boundary. Combine
route controls, Security Groups, NACLs, IAM, application authentication
and encryption.

## 17.2 High availability

-   Deploy application capacity across at least two AZs.
-   Use load balancers spanning multiple AZs.
-   Spread EKS nodes and replicas across AZs.
-   Use one NAT Gateway per AZ when the design requires resilient
    AZ-local egress.
-   Ensure critical VPC Endpoints are available in multiple AZs where
    applicable.
-   Avoid dependencies on one subnet, one AZ or one egress appliance.

## 17.3 Cost optimization

-   NAT Gateways have hourly and data processing costs; delete unused
    gateways and release unused EIPs.
-   Interface endpoints generally incur hourly and data processing
    costs; deploy only the endpoints needed.
-   S3 and DynamoDB Gateway Endpoints have no hourly endpoint charge and
    can reduce NAT processing costs for those services.
-   Flow Logs stored in CloudWatch Logs or S3 can incur ingestion,
    storage and query costs.
-   Review cross-AZ data transfer.
-   Use AWS Budgets and Cost Explorer to monitor spend.
-   Do not remove a required production dependency merely to save cost;
    evaluate security, availability and operational impact.

## 17.4 Centralized egress and multi-account architecture

For larger organizations, consider: - AWS Transit Gateway to connect
multiple VPCs and on-premises networks. - A dedicated network or egress
VPC with centralized inspection. - AWS Network Firewall or approved
third-party network appliances. - AWS Site-to-Site VPN or Direct Connect
for hybrid connectivity. - AWS IPAM to manage address allocation across
accounts and Regions. - Separate accounts for production,
non-production, security and network functions.

Centralized egress improves governance but adds routing complexity,
inspection capacity requirements and potential cross-AZ/cross-VPC costs.
Design for failure and avoid creating a single bottleneck.

## 17.5 Infrastructure as Code and governance

For Terraform-managed networks: - Use reusable modules for VPC, subnets,
route tables, NAT, endpoints and security controls. - Pass CIDRs, AZs
and environment-specific values through variables. - Use stable naming
and consistent tags. - Keep route table associations explicit. - Avoid
broad `0.0.0.0/0` rules unless required and justified. - Review
Terraform plans before applying. - Use policy-as-code and CI checks to
detect risky network rules. - Protect Terraform state and restrict who
can change networking. - Document intended traffic flows and decisions.

## 17.6 Security layers are not interchangeable

  -----------------------------------------------------------------------
  Layer                               Primary question
  ----------------------------------- -----------------------------------
  Route table                         Where does this traffic go?

  IGW / NAT / VPC Endpoint            What connectivity path is
                                      available?

  Security Group                      Is this resource's traffic allowed?

  NACL                                Is this subnet's traffic allowed?

  IAM                                 Is this identity authorized to call
                                      the AWS API?

  Resource policy                     Is this identity/resource allowed
                                      by the destination policy?

  TLS                                 Is application traffic encrypted in
                                      transit?

  DNS                                 What address does the service name
                                      resolve to?
  -----------------------------------------------------------------------

------------------------------------------------------------------------

# 18. Quick revision sheet

  -----------------------------------------------------------------------
  Component                           Remember this
  ----------------------------------- -----------------------------------
  VPC                                 Regional, logically isolated
                                      network

  CIDR                                Defines the IP address range

  Availability Zone                   Isolated location within a Region

  Subnet                              AZ-specific segment of a VPC CIDR

  Public subnet                       Has a route to an IGW

  Private subnet                      No direct route to an IGW

  Internet Gateway                    VPC connectivity to the internet

  Route table                         Chooses next hop based on
                                      destination

  Local route                         Enables VPC-CIDR routing

  NAT Gateway                         Outbound IPv4 access for private
                                      workloads

  Elastic IP                          Static public IPv4 address

  Security Group                      Stateful resource/ENI firewall

  NACL                                Stateless subnet firewall

  Gateway Endpoint                    Private route-table-based access to
                                      S3/DynamoDB

  Interface Endpoint                  PrivateLink endpoint ENIs for
                                      supported services

  VPC Flow Logs                       Metadata about IP traffic

  Reachability Analyzer               Analyzes network path reachability

  Route 53 Resolver                   DNS resolution and hybrid DNS
                                      integration

  Transit Gateway                     Hub-and-spoke connectivity across
                                      networks
  -----------------------------------------------------------------------

------------------------------------------------------------------------

# 19. Interview questions --- networking fundamentals

Try answering these without looking at the guide.

1.  What is an Amazon VPC, and why do we create one?
2.  What is CIDR? Explain `10.0.0.0/16` and `10.0.1.0/24`.
3.  How many usable IPv4 addresses are available in an AWS `/24` subnet?
4.  What is the difference between a VPC and a subnet?
5.  Can a VPC span multiple Availability Zones? Can a subnet span
    multiple AZs?
6.  What makes a subnet public or private?
7.  What is an Internet Gateway, and how does an EC2 instance use it?
8.  Does attaching an IGW automatically make every subnet public?
9.  What is the purpose of the `local` route in a route table?
10. What is the difference between a main route table and a custom route
    table?
11. How does AWS select a route when multiple routes match?
12. What happens if a private subnet has no NAT Gateway route?

# 20. Interview questions --- routing, security and endpoints

13. Explain the complete traffic flow from a private EC2 instance to the
    internet through a NAT Gateway.
14. Why does a public NAT Gateway need an Elastic IP?
15. Does a NAT Gateway allow unsolicited inbound connections to private
    instances?
16. What is the difference between an Internet Gateway and a NAT
    Gateway?
17. Why is one NAT Gateway per AZ often recommended for production?
18. What happens to private subnet internet access if the NAT Gateway's
    AZ fails?
19. What is the difference between a Security Group and a Network ACL?
20. Why are Security Groups stateful and NACLs stateless?
21. Why must NACL rules account for ephemeral ports?
22. Can a Security Group explicitly deny traffic?
23. How would you allow an ALB to access an EC2 application without
    opening the application port to the internet?
24. What is a VPC Endpoint, and why would you use one?
25. Compare Gateway Endpoints and Interface Endpoints.
26. How can a private EC2 instance access S3 without NAT?
27. Which endpoints are typically required for private EKS nodes to pull
    images from private ECR without NAT?
28. Does a VPC Endpoint bypass IAM and S3 bucket policies?
29. What is AWS PrivateLink?
30. What is the purpose of private DNS on an Interface Endpoint?

# 21. Architect-level scenario questions

31. You have three VPCs in different AWS accounts. They need controlled
    communication. How would you design connectivity, routing and
    segmentation?
32. Your organization has 50 VPCs and wants centralized inspection of
    outbound traffic. Would you use Transit Gateway and a centralized
    egress VPC? Explain the trade-offs.
33. Your EKS nodes are in private subnets and NAT costs are high. How
    would you reduce NAT dependency without breaking image pulls,
    logging, secrets retrieval or other AWS integrations?
34. A private EC2 instance can reach an S3 bucket but cannot reach ECR.
    How would you troubleshoot the difference?
35. An application behind an ALB is timing out. How would you isolate
    whether the problem is routing, Security Groups, NACLs, DNS,
    application health or IAM?
36. A custom NACL allows inbound HTTPS, but clients cannot complete
    connections. What might be missing?
37. Your two-AZ application uses one NAT Gateway in AZ A. What happens
    if AZ A fails, and how would you improve the design?
38. Two VPCs have overlapping CIDR ranges. What problems does this
    create, and what are your options?
39. How would you design IP addressing for 100 AWS accounts, multiple
    environments, EKS clusters and on-premises connectivity?
40. How would you enforce governance so that teams cannot accidentally
    expose private workloads or create unrestricted Security Group
    rules?

## Suggested answer framework for scenario questions

Structure an architect-level answer in this order:

1.  **Requirements:** availability, security, scale, latency, compliance
    and cost.
2.  **Traffic flows:** identify source, destination, protocol, port and
    direction.
3.  **Addressing:** CIDR plan, subnet sizing and overlap checks.
4.  **Routing:** route tables, gateways, endpoints and network
    connectivity.
5.  **Security:** Security Groups, NACLs, IAM and resource policies.
6.  **Resilience:** AZ design, failure modes and recovery.
7.  **Operations:** monitoring, logging, troubleshooting and change
    governance.
8.  **Cost:** NAT, endpoint, data transfer and logging costs.
9.  **Validation:** Terraform plan, Reachability Analyzer, Flow Logs and
    application-level tests.

------------------------------------------------------------------------

# 22. Interview Questions — Model Answers

The following answers correspond to the 40 interview questions listed in Sections 19–21. Use them to revise the concepts and practice explaining design decisions, traffic flows, security controls, availability and cost trade-offs.

# Part 1 --- Networking fundamentals

## 1. What is an Amazon VPC, and why do we create one?

An Amazon Virtual Private Cloud (VPC) is a logically isolated network in
an AWS Region. It gives us control over IP addressing, subnets, routing,
gateways, endpoints and network-level security.

We create a VPC to establish a controlled network boundary for
workloads. For example, in our platform we place internet-facing load
balancers in public subnets and application servers or EKS nodes in
private subnets. Route tables define connectivity, while Security Groups
and NACLs filter traffic.

A VPC is regional; its subnets are associated with individual
Availability Zones.

## 2. What is CIDR? Explain `10.0.0.0/16` and `10.0.1.0/24`.

CIDR stands for Classless Inter-Domain Routing. It represents an IP
network using an address and a prefix length.

-   `10.0.0.0/16` has 16 network bits and 16 host bits, giving 65,536
    total IPv4 addresses. It is a typical VPC-sized range.
-   `10.0.1.0/24` has 24 network bits and 8 host bits, giving 256 total
    addresses. It is a common subnet-sized range.

A smaller prefix number represents a larger address range. The subnet
CIDR must be contained within a VPC CIDR and should not overlap with
networks that need to communicate with it.

## 3. How many usable IPv4 addresses are available in an AWS `/24` subnet?

A `/24` contains 256 total IPv4 addresses. AWS reserves five addresses
in every IPv4 subnet, so 251 are usable by customers.

The reserved addresses are the network address, VPC router, DNS, a
reserved future-use address and the final address traditionally
associated with broadcast. AWS reserves the final address even though
VPC does not support traditional broadcast.

## 4. What is the difference between a VPC and a subnet?

A VPC is the regional virtual network boundary. A subnet is a smaller IP
range carved out of a VPC and placed in exactly one Availability Zone.

A VPC can span multiple AZs, but a subnet cannot. We create multiple
subnets across AZs to segment workloads and provide fault isolation.
Each subnet is associated with one route table at a time.

## 5. Can a VPC span multiple Availability Zones? Can a subnet span multiple AZs?

A VPC spans the Availability Zones in its Region. A subnet is
AZ-specific and cannot span AZs.

For high availability, create equivalent subnets in multiple AZs and
deploy redundant application capacity across them. For example, an ALB
can use subnets in two or more AZs, while EKS worker nodes can be
distributed across those AZs.

## 6. What makes a subnet public or private?

The subnet's routing configuration determines whether it is
conventionally public or private.

A public subnet has a route to an Internet Gateway, commonly
`0.0.0.0/0 → IGW`. A private subnet has no direct route to an IGW. It
may have a default route to a NAT Gateway for outbound IPv4 access, or
specific routes to VPC Endpoints and other networks.

A route to an IGW alone does not make an EC2 instance
internet-reachable. The instance also needs suitable public addressing,
and Security Groups and NACLs must permit the traffic.

## 7. What is an Internet Gateway, and how does an EC2 instance use it?

An Internet Gateway is a horizontally scaled, redundant VPC component
that enables communication between a VPC and the internet.

For IPv4 internet connectivity, an EC2 instance typically needs a public
IPv4 address or Elastic IP, its subnet route table needs a route to the
IGW, and its Security Group and NACL must permit the required traffic.
The IGW performs the public/private IPv4 address mapping.

The IGW is attached to the VPC, while route tables direct traffic to it.

## 8. Does attaching an IGW automatically make every subnet public?

No. Attaching an IGW only makes it available to the VPC. A subnet is
considered public when its associated route table has a route to the
IGW.

Even then, an instance generally needs a public IPv4 address or Elastic
IP and permissive-enough security rules to be reachable. Private subnets
should not have a direct default route to the IGW.

## 9. What is the purpose of the `local` route in a route table?

AWS automatically creates a `local` route for the VPC's CIDR range. It
allows resources with addresses in the VPC CIDR to communicate through
the VPC network without sending that traffic to an IGW or NAT Gateway.

For example:

  Destination     Target
  --------------- ---------
  `10.0.0.0/16`   `local`

Security Groups and NACLs still apply. The local route provides a
network path; it does not authorize every connection.

## 10. What is the difference between a main route table and a custom route table?

Every VPC has a main route table. A subnet without an explicit route
table association uses the main route table.

A custom route table is created for a particular routing purpose and
explicitly associated with one or more subnets. For example, public
subnets can use a route table with an IGW default route, while private
subnets use a route table with a NAT route or endpoint-specific routes.

For production, explicitly associate subnets with intentionally designed
route tables instead of relying accidentally on permissive main-table
defaults.

## 11. How does AWS select a route when multiple routes match?

AWS uses longest-prefix match: the route with the most specific
destination prefix is selected.

For example, a private route table may contain: -
`0.0.0.0/0 → NAT Gateway` - A more-specific S3 managed prefix-list route
→ S3 Gateway Endpoint

Traffic matching the S3 prefix list uses the endpoint route, while other
IPv4 destinations use the NAT route. Where routes have equal prefix
lengths, AWS applies its documented route-priority rules.

## 12. What happens if a private subnet has no NAT Gateway route?

The subnet loses that NAT-based path to arbitrary external IPv4
destinations. Workloads may still communicate within the VPC through the
local route, reach services through configured VPC Endpoints, or use
other explicitly configured network paths such as VPN or Transit
Gateway.

For example, an EC2 instance may still reach S3 through an S3 Gateway
Endpoint, but it will not automatically be able to download packages
from a public Linux repository. A VPC Endpoint is not general-purpose
internet access.

------------------------------------------------------------------------

# Part 2 --- Routing, security and endpoints

## 13. Explain the complete traffic flow from a private EC2 instance to the internet through a NAT Gateway.

Assume the NAT Gateway is a public NAT Gateway deployed in a public
subnet.

1.  The EC2 instance sends an outbound packet to an external IPv4
    destination.
2.  The private subnet's route table matches the default route
    `0.0.0.0/0` and forwards the packet to the NAT Gateway.
3.  The NAT Gateway translates the private source address to its
    associated public Elastic IP.
4.  The NAT Gateway's public subnet route table sends the packet to the
    Internet Gateway.
5.  The IGW provides internet connectivity.
6.  Response traffic returns to the NAT Gateway, which translates the
    destination back to the private instance's address.

The private instance does not need a public IPv4 address. Its Security
Group must allow the outbound connection, and NACL rules must permit
both directions.

## 14. Why does a public NAT Gateway need an Elastic IP?

A public NAT Gateway needs a stable public IPv4 address to represent
private resources when they connect to IPv4 destinations outside the
VPC. The Elastic IP is associated with the NAT Gateway and is used for
source address translation.

External services may also allowlist that public address. The EIP does
not make the private EC2 instance directly reachable.

## 15. Does a NAT Gateway allow unsolicited inbound connections to private instances?

No. A NAT Gateway supports connections initiated from the private side
and the corresponding response traffic. It does not provide general
inbound port forwarding for internet hosts to initiate connections to
private instances.

For controlled inbound application access, use an appropriate service
such as an internet-facing ALB or NLB, with the application workload
remaining in private subnets.

## 16. What is the difference between an Internet Gateway and a NAT Gateway?

An Internet Gateway provides a path between a VPC and the internet for
resources configured for internet connectivity. A public NAT Gateway
allows private IPv4 resources to initiate outbound connections to
external IPv4 destinations without giving those resources public IP
addresses.

  -----------------------------------------------------------------------
  Internet Gateway                    Public NAT Gateway
  ----------------------------------- -----------------------------------
  Attached to the VPC                 Deployed in a subnet

  Used by public-subnet routing       Used by private-subnet routing

  Supports public IPv4/IPv6           Provides outbound IPv4 translation
  connectivity as configured          

  Does not itself provide NAT for     Uses an Elastic IP
  private instances                   

  No hourly NAT processing charge     Hourly and data processing charges
                                      apply
  -----------------------------------------------------------------------

## 17. Why is one NAT Gateway per AZ often recommended for production?

A single NAT Gateway creates an availability dependency on the AZ in
which it is deployed. If private subnets in multiple AZs all route
through one NAT Gateway, an outage in that AZ can disrupt their outbound
connectivity. It can also create cross-AZ data transfer charges and
latency.

A common production pattern is one NAT Gateway per AZ, with private
subnets in each AZ routing through the NAT Gateway in the same AZ. This
improves AZ fault isolation and avoids cross-AZ NAT traffic, at a higher
fixed cost.

The final design should be based on availability requirements, traffic
volume, cost and acceptable failure modes.

## 18. What happens to private subnet internet access if the NAT Gateway's AZ fails?

If private subnets in other AZs depend on a NAT Gateway in the failed
AZ, their outbound internet connectivity may be disrupted. Workloads can
continue to communicate through unaffected VPC-local routes and any
independently available endpoints, but the NAT path is unavailable.

A per-AZ NAT design reduces this dependency: each AZ's private subnets
use a NAT Gateway in that same AZ. It does not eliminate every egress
failure, but it improves fault isolation.

## 19. What is the difference between a Security Group and a Network ACL?

A Security Group is a stateful firewall associated with a resource's
network interface. It supports allow rules only; response traffic for an
allowed connection is automatically permitted.

A Network ACL is a stateless filter associated with a subnet. It
supports both allow and deny rules, and inbound and outbound traffic are
evaluated independently. Rules are evaluated in ascending rule-number
order, with the first matching rule taking effect.

Use Security Groups for fine-grained workload access. Use NACLs for
subnet-level guardrails or explicit deny requirements.

## 20. Why are Security Groups stateful and NACLs stateless?

A stateful Security Group tracks connection state. If inbound traffic is
allowed, the response traffic is automatically permitted, even if there
is no matching outbound rule for the response packet.

A stateless NACL evaluates each direction independently. If inbound TCP
443 is allowed, the return packet still needs to match an outbound rule,
often involving the client's ephemeral port. This gives NACLs explicit
control but requires more careful rule design.

## 21. Why must NACL rules account for ephemeral ports?

When a client initiates a TCP connection to a server's port 443, the
client usually uses a temporary source port from an ephemeral port
range. The server's response is sent back to that client port.

Because NACLs are stateless, the response traffic must be explicitly
allowed in the opposite direction. If the NACL permits inbound TCP 443
but blocks the relevant outbound ephemeral ports, the TCP handshake or
response flow can fail.

The exact ephemeral range depends on the operating system and client
behavior; use the appropriate range for the workloads and validate it
rather than blindly opening all ports.

## 22. Can a Security Group explicitly deny traffic?

No. Security Groups support allow rules only. Traffic not explicitly
allowed by any Security Group associated with the network interface is
denied by default.

For explicit deny rules at subnet level, a Network ACL can be used. For
broader network inspection and filtering requirements, consider AWS
Network Firewall or an appropriate network security appliance.

## 23. How would you allow an ALB to access an EC2 application without opening the application port to the internet?

Create separate Security Groups.

-   ALB SG: allow inbound HTTPS 443 from the intended client CIDRs.
    Allow outbound application traffic on the required port, such as TCP
    8080, to the application SG.
-   Application SG: allow inbound TCP 8080 only from the ALB SG.

Place the ALB in public subnets and the EC2 instances in private
subnets. Configure the target group health check and ensure NACLs and
routes permit the path. This limits application-port access to traffic
originating from the ALB rather than the internet at large.

## 24. What is a VPC Endpoint, and why would you use one?

A VPC Endpoint provides private connectivity from a VPC to supported AWS
services or endpoint services. It can avoid routing that service traffic
through a NAT Gateway or public internet path.

For example, an S3 Gateway Endpoint lets private EC2 instances access S3
using a route-table entry. An ECR Interface Endpoint lets private
workloads reach ECR APIs through private endpoint network interfaces.

Endpoints can reduce NAT dependency, improve security posture and
support private-subnet architectures. They do not provide general
internet connectivity and do not bypass IAM or resource policies.

## 25. Compare Gateway Endpoints and Interface Endpoints.

**Gateway Endpoints** support S3 and DynamoDB. They are configured in
route tables, do not create endpoint ENIs in subnets, and have no hourly
endpoint charge.

**Interface Endpoints** use AWS PrivateLink and create endpoint ENIs
with private IP addresses in selected subnets. They support many AWS
services, have Security Groups, can use private DNS and generally incur
hourly and data processing charges.

Choose the endpoint type supported by the target service and design for
required AZ coverage, DNS, endpoint policies and security controls.

## 26. How can a private EC2 instance access S3 without NAT?

Create an S3 Gateway VPC Endpoint and associate it with the route table
used by the private subnet. AWS adds a route for the S3 managed prefix
list with the endpoint as the target.

The instance can then reach S3 over the AWS network without using NAT
for that S3 path. Access is still controlled by the instance's IAM
permissions, S3 bucket policy and endpoint policy where configured. DNS
and Region considerations must also be correct.

## 27. Which endpoints are typically required for private EKS nodes to pull images from private ECR without NAT?

For a typical private EKS node pulling from private ECR without NAT,
configure:

1.  `com.amazonaws.<region>.ecr.api` Interface Endpoint for ECR API
    operations.
2.  `com.amazonaws.<region>.ecr.dkr` Interface Endpoint for Docker
    Registry API operations.
3.  S3 Gateway Endpoint because ECR image layers are stored in S3.

Also validate: - Endpoint private DNS and VPC DNS settings. - Endpoint
SG ingress on TCP 443 from the node SG. - Node IAM permissions to
authenticate and retrieve image layers. - ECR repository policy, if
applicable. - Endpoint and route table associations. - Other
dependencies such as STS, CloudWatch Logs, Secrets Manager or external
registries, if the workloads need them.

Endpoint requirements vary with the cluster features and workload
dependencies. A private cluster's complete dependency list must be
designed, not assumed.

## 28. Does a VPC Endpoint bypass IAM and S3 bucket policies?

No. A VPC Endpoint provides a network path; it does not automatically
grant authorization.

For S3, the request is still subject to identity-based IAM permissions,
bucket policies, and any applicable endpoint policy or organization
controls. An endpoint policy can restrict which resources and actions
may be accessed through that endpoint, but it does not replace IAM or
the bucket policy.

Network connectivity and authorization are separate checks.

## 29. What is AWS PrivateLink?

AWS PrivateLink is a technology for privately accessing supported
services over private IP connectivity, without exposing traffic to the
public internet.

Interface VPC Endpoints use PrivateLink. They create endpoint network
interfaces in consumer subnets, and traffic is sent to the service over
AWS's network. PrivateLink can be used to access AWS services, services
hosted by other AWS accounts, and supported SaaS offerings.

It is useful for private service consumption across account and VPC
boundaries without requiring broad network-level connectivity such as
VPC peering.

## 30. What is the purpose of private DNS on an Interface Endpoint?

Private DNS allows the standard regional AWS service hostname to resolve
to the private IP addresses of the interface endpoint from within the
VPC, where the service supports it.

Applications can continue using the normal service hostname and do not
need endpoint-specific DNS names. This simplifies application
configuration and helps keep service traffic on the private endpoint
path.

It requires appropriate VPC DNS settings and must be
supported/configured for the endpoint service. Custom DNS and hybrid DNS
designs may need additional Route 53 Resolver configuration.

------------------------------------------------------------------------

# Part 3 --- Architect-level scenario answers

## 31. You have three VPCs in different AWS accounts. They need controlled communication. How would you design connectivity, routing and segmentation?

First establish requirements: which VPCs need to communicate, which
ports and protocols are required, expected traffic volume, latency,
security boundaries, availability and whether on-premises networks are
involved.

For a small number of VPCs with limited connectivity, VPC Peering may be
suitable. It is point-to-point and does not provide transitive routing.

For many VPCs and hybrid connectivity, AWS Transit Gateway is usually a
better hub-and-spoke option. Attach the VPCs, use separate Transit
Gateway route tables to segment environments, and explicitly control
which attachments can communicate.

Use non-overlapping CIDRs. Apply Security Groups and NACLs within each
VPC, and use IAM/resource policies for AWS service access. Centralize
DNS resolution if required. Enable appropriate Flow Logs and CloudTrail
monitoring, and test intended and prohibited paths.

## 32. Your organization has 50 VPCs and wants centralized inspection of outbound traffic. Would you use Transit Gateway and a centralized egress VPC? Explain the trade-offs.

A common design is a Transit Gateway connected to workload VPCs and a
dedicated egress/inspection VPC. Workload VPC default routes send
outbound traffic to the Transit Gateway; Transit Gateway route tables
steer it through inspection appliances or AWS Network Firewall and then
through NAT Gateways to the internet.

Benefits: - Centralized egress policy and inspection. - Consistent
logging and governance. - Reduced duplication of egress
infrastructure. - Central management across many VPCs.

Trade-offs: - Transit Gateway, inspection, NAT and data processing
costs. - Additional routing and troubleshooting complexity. - Potential
cross-AZ traffic and latency. - The egress VPC can become a critical
dependency or bottleneck.

Design for multi-AZ resilience, appliance scaling, symmetric routing
where required, failure handling and route isolation. Compare
centralized egress with distributed per-VPC egress based on scale, risk
and cost.

## 33. Your EKS nodes are in private subnets and NAT costs are high. How would you reduce NAT dependency without breaking image pulls, logging, secrets retrieval or other AWS integrations?

Start by inventorying every outbound dependency from the nodes,
control-plane integrations and workloads. Separate AWS service traffic
from arbitrary internet traffic.

Create required VPC Endpoints, for example: - ECR API and ECR Docker
Registry interface endpoints. - S3 Gateway Endpoint for ECR image layers
and application S3 access. - CloudWatch Logs interface endpoint if
sending logs to CloudWatch Logs privately. - STS endpoint if workloads
call regional STS APIs. - Secrets Manager and KMS endpoints if
applications use those services. - Systems Manager endpoints if using
SSM for node management.

Then validate private DNS, endpoint SGs, route tables, IAM roles,
repository policies, endpoint policies and DNS resolution. Use Flow Logs
and application tests to identify remaining NAT traffic.

For public registries, external APIs or package repositories, endpoints
may not exist. Options include a controlled egress proxy, internal
artifact mirror, private registry replication or retaining limited NAT
egress. Do not remove NAT until every dependency has a tested path.

## 34. A private EC2 instance can reach an S3 bucket but cannot reach ECR. How would you troubleshoot the difference?

S3 may work through a configured S3 Gateway Endpoint, while ECR needs
separate interface endpoints and S3 access for image layers.

Check in this order: 1. Confirm the instance's subnet and route table
association. 2. Confirm the S3 Gateway Endpoint is associated with the
route table and S3 access is authorized. 3. Check whether ECR API and
ECR Docker Registry interface endpoints exist in the correct Region and
are available. 4. Check private DNS resolution for ECR hostnames. 5.
Check endpoint SG ingress on TCP 443 from the instance SG. 6. Check
instance SG egress and NACL rules. 7. Check IAM permissions, including
ECR authorization token and image download permissions. 8. Check
repository policy and endpoint policy. 9. Confirm the S3 Gateway
Endpoint path is available for ECR image layers. 10. Review Flow Logs
and test DNS/TLS connectivity from the instance.

This separates DNS, network reachability and authorization failures.

## 35. An application behind an ALB is timing out. How would you isolate whether the problem is routing, Security Groups, NACLs, DNS, application health or IAM?

Use a layered diagnostic sequence:

1.  **DNS:** Confirm the application hostname resolves to the expected
    ALB DNS name and that the client resolves it correctly.
2.  **ALB health:** Check listener rules, target group registration,
    health-check path, port, protocol and target health reason.
3.  **Security Groups:** Confirm client-to-ALB ingress, ALB-to-target
    egress and target SG ingress from the ALB SG.
4.  **NACLs:** Check subnet inbound/outbound rules and ephemeral ports.
5.  **Routing:** Confirm ALB subnet routes, target subnet local routing
    and any required connected-network routes.
6.  **Application:** Test the application locally on the target, inspect
    logs, CPU, memory, connection pools and dependencies.
7.  **IAM:** If the application is reachable but fails when calling AWS
    services, check its IAM role and resource policies. IAM generally
    does not explain a TCP connection timeout to the ALB itself.
8.  **Observability:** Inspect ALB access logs, target health,
    CloudWatch metrics, application logs and VPC Flow Logs.

Use Reachability Analyzer for supported network paths. Change one
variable at a time and verify after each change.

## 36. A custom NACL allows inbound HTTPS, but clients cannot complete connections. What might be missing?

The NACL is stateless. Allowing inbound TCP 443 is not sufficient by
itself.

The return traffic from the server to the client's ephemeral source port
must also be allowed by the outbound NACL rules. Depending on the
direction of the connection and subnet placement, ensure the relevant
inbound and outbound ephemeral port ranges are permitted on both sides.

Also verify route tables, Security Groups, target health and application
listeners. Do not assume every timeout is caused by the NACL.

## 37. Your two-AZ application uses one NAT Gateway in AZ A. What happens if AZ A fails, and how would you improve the design?

Private subnets in AZ B that route through the NAT Gateway in AZ A may
lose outbound internet access when AZ A or the NAT Gateway becomes
unavailable. Their internal application traffic may still work if its
paths and dependencies are healthy, but package downloads, external APIs
or other egress-dependent operations can fail.

For stronger AZ resilience, deploy one NAT Gateway per AZ and configure
each private subnet to use the NAT Gateway in its own AZ. This avoids a
single-AZ egress dependency and reduces cross-AZ NAT traffic.

For workloads that only need AWS services, add appropriate VPC Endpoints
to reduce NAT dependency. Document the cost versus availability
trade-off.

## 38. Two VPCs have overlapping CIDR ranges. What problems does this create, and what are your options?

Overlapping CIDRs create ambiguous IP routing. VPC Peering does not
support routing between overlapping VPC CIDR blocks, and many other
network integration patterns become difficult or impossible without
translation or redesign.

Preferred options: - Renumber one VPC using a non-overlapping CIDR, if
feasible. - Use AWS IPAM and a formal address allocation strategy to
prevent future overlap. - For constrained legacy cases, consider
proxy/application-level integration or carefully designed NAT-based
translation where supported and appropriate.

Do not assume Transit Gateway automatically solves overlapping CIDRs. It
does not remove the underlying address ambiguity for ordinary routing.

## 39. How would you design IP addressing for 100 AWS accounts, multiple environments, EKS clusters and on-premises connectivity?

I would start with centralized IPAM and an enterprise address plan.

1.  Inventory existing on-premises, cloud, partner and acquired-company
    ranges.
2.  Reserve large non-overlapping supernets for AWS and allocate smaller
    blocks to Regions, accounts and environments.
3.  Use separate VPC CIDRs for production, non-production, shared
    services, security and network accounts where the governance model
    requires it.
4.  Reserve enough subnet capacity per AZ for EKS nodes, pods, load
    balancers, interface endpoints and future growth.
5.  Consider Amazon VPC CNI behavior, pod density, prefix delegation and
    custom networking when sizing EKS subnets.
6.  Reserve expansion space and avoid consuming the entire allocation at
    initial deployment.
7.  Document allocations and automate assignment with AWS VPC IPAM.
8.  Validate overlap with on-premises routes before VPN or Direct
    Connect integration.

The exact prefix sizes should be calculated from expected workloads,
growth, AZ count and service limits rather than chosen arbitrarily.

## 40. How would you enforce governance so that teams cannot accidentally expose private workloads or create unrestricted Security Group rules?

Use preventive, detective and corrective controls.

**Preventive controls** - Provide approved Terraform modules and
self-service templates with secure defaults. - Enforce policy-as-code in
CI/CD to reject public IP assignment or risky SG rules unless explicitly
approved. - Use AWS Organizations SCPs and account guardrails where
suitable. - Restrict who can modify route tables, IGWs, NAT, endpoints
and Security Groups through least-privilege IAM. - Separate network
administration from application-team permissions.

**Detective controls** - Enable AWS Config managed/custom rules to
detect unrestricted ingress and noncompliant network configuration. -
Use CloudTrail to audit changes. - Use Security Hub and centralized
security monitoring. - Analyze VPC Flow Logs and periodically review
exposure.

**Corrective controls** - Route findings to ticketing or incident
workflows. - Use approved automation to remediate clearly defined
misconfigurations. - Require exceptions to have an owner, justification,
expiry and review.

Governance should enable teams to deploy safely without requiring manual
network-team intervention for every routine change.

------------------------------------------------------------------------

# Part 4 --- Architect-level interview answer framework

For scenario questions, use this sequence rather than jumping
immediately to an AWS service name.

1.  **Clarify requirements:** availability, security, scale, latency,
    compliance, recovery objectives and cost.
2.  **Describe traffic flows:** source, destination, protocol, port and
    direction.
3.  **Plan addressing:** CIDRs, subnet sizing, AZ placement and overlap.
4.  **Design routing:** route tables, IGWs, NAT, endpoints, Transit
    Gateway and hybrid connectivity.
5.  **Apply security:** Security Groups, NACLs, IAM, resource policies,
    encryption and inspection.
6.  **Design resilience:** AZ failure behavior, redundant components and
    recovery.
7.  **Plan operations:** Flow Logs, CloudTrail, metrics, alerting,
    troubleshooting and change control.
8.  **Evaluate cost:** NAT, endpoints, data transfer, inspection and
    logging.
9.  **Validate:** Terraform plan, policy checks, Reachability Analyzer,
    Flow Logs and application-level tests.

A strong architect-level answer explains not only the selected design,
but also why alternatives were rejected and what trade-offs remain.

------------------------------------------------------------------------

# Part 5 --- Rapid-fire revision

  -----------------------------------------------------------------------
  Question                            Short answer
  ----------------------------------- -----------------------------------
  Is a VPC regional?                  Yes.

  Is a subnet regional?               No, it belongs to one AZ.

  What makes a subnet public?         A route to an Internet Gateway.

  Does an IGW assign public IPs?      No. Public addressing must also be
                                      configured.

  What does a route table do?         Selects the next hop for traffic
                                      based on destination.

  What is the VPC local route for?    VPC-CIDR internal routing.

  Is a Security Group stateful?       Yes.

  Is a NACL stateful?                 No.

  Can an SG deny a rule explicitly?   No; it supports allow rules only.

  Can a NACL deny traffic?            Yes.

  What does NAT Gateway provide?      Outbound IPv4 connectivity for
                                      private resources.

  Does NAT provide general inbound    No.
  access?                             

  Which endpoint supports S3?         S3 Gateway Endpoint is the common
                                      cost-effective VPC pattern.

  Which endpoint supports ECR?        Interface Endpoints for ECR API and
                                      Docker Registry.

  Does an endpoint bypass IAM?        No.

  What is PrivateLink?                Private service connectivity using
                                      private IPs and endpoint ENIs.

  What does Flow Logs capture?        IP traffic metadata, not packet
                                      payload.

  What does Reachability Analyzer do? Analyzes whether a supported
                                      network path is possible.
  -----------------------------------------------------------------------

------------------------------------------------------------------------

---

# 23. Milestone 2 completion checklist

Use this checklist to confirm your understanding and implementation.

-   [ ] I can explain why we created a VPC.
-   [ ] I can calculate and plan CIDR ranges without overlap.
-   [ ] I understand why subnets are AZ-specific.
-   [ ] I can distinguish public and private subnet routing.
-   [ ] I can explain the role of the IGW.
-   [ ] I can trace a private subnet's traffic through a NAT Gateway.
-   [ ] I understand why the NAT Gateway used an Elastic IP.
-   [ ] I can explain route table associations and longest-prefix match.
-   [ ] I can explain Security Groups versus NACLs, including
    statefulness.
-   [ ] I can explain Gateway versus Interface VPC Endpoints.
-   [ ] I can describe how private EKS nodes pull images from ECR
    without NAT.
-   [ ] I can troubleshoot a blocked network path methodically.
-   [ ] I can explain the availability and cost trade-offs of NAT per
    AZ.
-   [ ] I can explain how I would scale this network across accounts and
    Regions.

------------------------------------------------------------------------

# 24. Official AWS documentation

Use these as the authoritative references when validating service
behavior and current limits:

-   [Amazon VPC User
    Guide](https://docs.aws.amazon.com/vpc/latest/userguide/what-is-amazon-vpc.html)
-   [VPC CIDR
    blocks](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-cidr-blocks.html)
-   [Subnets](https://docs.aws.amazon.com/vpc/latest/userguide/configure-subnets.html)
-   [Route
    tables](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Route_Tables.html)
-   [Internet
    gateways](https://docs.aws.amazon.com/vpc/latest/userguide/VPC_Internet_Gateway.html)
-   [NAT
    gateways](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-nat-gateway.html)
-   [Security
    groups](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-security-groups.html)
-   [Network
    ACLs](https://docs.aws.amazon.com/vpc/latest/userguide/vpc-network-acls.html)
-   [VPC
    endpoints](https://docs.aws.amazon.com/vpc/latest/privatelink/vpc-endpoints.html)
-   [ECR interface
    endpoints](https://docs.aws.amazon.com/AmazonECR/latest/userguide/vpc-endpoints.html)
-   [VPC Flow
    Logs](https://docs.aws.amazon.com/vpc/latest/userguide/flow-logs.html)
-   [Reachability
    Analyzer](https://docs.aws.amazon.com/vpc/latest/reachability/what-is-reachability-analyzer.html)
-   [Amazon EKS
    networking](https://docs.aws.amazon.com/eks/latest/userguide/eks-networking.html)

**End of consolidated Milestone 2 revision guide and interview answers.**
