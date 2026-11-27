# Enterprise AWS Cloud-Native Platform

A hands-on, Terraform-first project to design, provision, operate, and
troubleshoot an enterprise-style AWS platform for a fictional
financial-services application.

The project is designed to strengthen practical AWS skills while
building on existing experience in DevOps, Kubernetes, Terraform, CI/CD,
GitOps, SRE, and platform engineering.

> **Primary objective:** By the end of the project, be able to
> independently explain and implement how AWS infrastructure and
> services work together---not simply define individual services.

------------------------------------------------------------------------

## 1. Project goals

Build one integrated platform incrementally, implementing one milestone
at a time.

The project will provide practical experience with:

-   AWS account foundations, IAM, and security.
-   VPC networking and private/public connectivity.
-   EC2, Auto Scaling, and storage.
-   Load balancing and DNS.
-   Amazon EKS, ECR, and Kubernetes workload integrations.
-   Terraform modules, remote state, and infrastructure automation.
-   GitHub Actions and ArgoCD-based delivery.
-   Encryption, secrets, logging, monitoring, and alerting.
-   High availability, troubleshooting, backup, and disaster recovery.

### Working principles

1.  **Terraform-first:** Provision infrastructure with Terraform. Use
    the AWS Console only where necessary for initial account setup or
    verification---not as the primary provisioning method.
2.  **Learn by implementing:** Understand the service, design the
    architecture, write Terraform, deploy, validate, and troubleshoot.
3.  **Build progressively:** Each milestone should leave behind a
    working, documented result that becomes part of the final platform.
4.  **Understand service integration:** Practice how AWS services
    authenticate, communicate, and exchange data.
5.  **Control cost:** Use budgets, billing alerts, and deliberate
    teardown of resources that are not needed.

------------------------------------------------------------------------

## 2. Target architecture and technology scope

The final platform will bring together the following components. They
will be introduced gradually rather than deployed all at once.

  -----------------------------------------------------------------------
  Area                                Services and tools
  ----------------------------------- -----------------------------------
  Infrastructure as Code              Terraform, reusable modules, S3
                                      remote state

  Identity and access                 IAM roles and policies, STS, OIDC,
                                      IRSA, EKS Pod Identity

  Networking                          VPC, public/private subnets, route
                                      tables, Internet Gateway, NAT
                                      Gateway, VPC endpoints, Security
                                      Groups, NACLs

  Compute                             EC2, EBS, Launch Templates, Auto
                                      Scaling Groups

  Storage                             S3

  Containers                          Amazon EKS, managed node groups,
                                      ECR, Kubernetes

  Load balancing and DNS              ALB, Target Groups, AWS Load
                                      Balancer Controller, Route 53, TLS
                                      certificates

  CI/CD and GitOps                    GitHub Actions, AWS OIDC
                                      federation, ArgoCD

  Security and governance             KMS, Secrets Manager, CloudTrail,
                                      AWS Config, AWS WAF

  Observability                       CloudWatch, Prometheus, Grafana

  Reliability                         Multi-AZ design, backups, recovery,
                                      failure testing, cost optimization
  -----------------------------------------------------------------------

The precise design choices, service configuration, and optional
components will be finalized as the relevant milestones are implemented.

------------------------------------------------------------------------

## 3. Implementation roadmap

### Milestone 1 --- AWS account and Terraform foundation

**Topics** - AWS account setup and billing controls. - IAM users, roles,
and policies. - Terraform AWS provider configuration. - S3 remote state
and state locking. - Terraform modules and environment structure.

**Deliverables** - A safely configured AWS working environment. -
Terraform initialized and authenticated using an appropriate identity. -
Remote state configured. - Initial reusable Terraform project structure.

**Validation** - Confirm Terraform can authenticate and plan against the
intended AWS account. - Confirm state is stored remotely and access is
appropriately restricted.

### Milestone 2 --- AWS networking

**Topics** - VPC and CIDR planning. - Public and private subnets. -
Internet Gateway and NAT Gateway. - Route tables and routes. - Security
Groups and Network ACLs. - VPC endpoints.

**Deliverables** - A Terraform-managed VPC. - Public and private subnet
layout across Availability Zones. - Routing and security
configuration. - Network architecture diagram.

**Validation** - Verify expected connectivity from public and private
resources. - Verify that private resources do not receive unintended
direct internet exposure. - Explain the route taken by traffic to AWS
services and the internet.

### Milestone 3 --- AWS compute and storage

**Topics** - EC2 instances. - Launch Templates and Auto Scaling
Groups. - EBS volumes. - S3 buckets and bucket policies. - IAM instance
profiles and role-based access.

**Deliverables** - Terraform-managed EC2 compute. - An Auto Scaling
configuration. - S3 storage with appropriate access controls. - A
workload that accesses S3 using an IAM role rather than embedded
credentials.

**Validation** - Verify instance access and storage behavior. - Test
permitted and denied S3 operations. - Explain how an EC2 instance
obtains temporary credentials.

### Milestone 4 --- Load balancing and DNS

**Topics** - Application Load Balancer. - Target Groups and health
checks. - Route 53. - TLS certificates.

**Deliverables** - A load-balanced application endpoint. - Health checks
and routing configuration. - DNS configuration where a suitable domain
is available.

**Validation** - Verify healthy target registration and traffic
routing. - Test behavior when a target becomes unhealthy. - Explain the
request path from DNS to the application.

### Milestone 5 --- Amazon EKS

**Topics** - EKS cluster architecture. - Managed node groups. - EKS
networking. - ECR integration. - AWS Load Balancer Controller. - IRSA
and EKS Pod Identity. - EBS CSI Driver. - Cluster Autoscaler.

**Deliverables** - Terraform-managed EKS cluster and compute capacity. -
Container image stored in ECR. - Kubernetes application deployed to
EKS. - Load balancer integration. - Workload identity and
persistent-storage integration as appropriate.

**Validation** - Deploy, inspect, scale, and troubleshoot workloads. -
Verify pod access to AWS services through workload identity. - Explain
how traffic reaches a Kubernetes service and pod. - Practice cluster and
node-group operational tasks.

### Milestone 6 --- CI/CD and GitOps

**Topics** - GitHub Actions. - AWS OIDC federation. - Docker image build
and ECR push. - ArgoCD application deployment. - Application rollout and
rollback.

**Deliverables** - Automated image build and publication. - GitHub
Actions authentication to AWS using OIDC. - GitOps-based deployment to
EKS through ArgoCD.

**Validation** - Make a source change and follow it through the
pipeline. - Verify image publication and deployment synchronization. -
Test a failed rollout and recovery/rollback procedure.

### Milestone 7 --- Security and observability

**Topics** - KMS and Secrets Manager. - CloudTrail and AWS Config. -
CloudWatch logs, metrics, and alarms. - Prometheus and Grafana. -
Application and infrastructure monitoring.

**Deliverables** - Encryption and secrets-management configuration. -
Audit and configuration visibility. - Operational dashboards and
actionable alerts.

**Validation** - Verify audit events and relevant configuration
records. - Confirm secrets are not stored in source control or container
images. - Trigger a test alert and follow the signal to its source.

### Milestone 8 --- Production readiness

**Topics** - Multi-AZ architecture. - Failure scenarios and
troubleshooting. - Backup and recovery. - Cost optimization. - Security
review and architecture documentation.

**Deliverables** - Documented availability and recovery approach. -
Failure-test results and troubleshooting notes. - Cost and security
review. - Final architecture diagram and project walkthrough.

**Validation** - Demonstrate recovery from selected component
failures. - Explain availability trade-offs and known limitations. -
Identify resources that should be removed when the environment is not in
use.

------------------------------------------------------------------------

## 4. Learning and implementation workflow

Use the same workflow for each AWS service and milestone.

1.  **Understand:** Identify the problem the service solves and its core
    concepts.
2.  **Design:** Draw or describe how it fits into the platform and
    interacts with other services.
3.  **Implement:** Write Terraform configuration and reusable modules
    where appropriate.
4.  **Deploy:** Run Terraform in a controlled environment.
5.  **Validate:** Test the deployed behavior rather than relying only on
    a successful Terraform apply.
6.  **Troubleshoot:** Introduce or investigate realistic failure
    scenarios and record the resolution.
7.  **Explain:** Prepare a concise interview-style explanation,
    including security, networking, and design trade-offs.
8.  **Document:** Update the README, diagrams, and implementation notes.

Do not move on merely because Terraform applies successfully. The
milestone is complete when the infrastructure works, its behavior is
understood, and its important design decisions can be explained.

------------------------------------------------------------------------

## 5. Practical integration scenarios

A key objective is to develop confidence with questions that distinguish
hands-on experience from theoretical familiarity.

Examples to implement and explain during the project:

-   How does an EC2 instance access an S3 bucket without hardcoded
    access keys?
-   How can an S3 event invoke a Lambda function, and how does that
    function get permission to read an object?
-   How does a workload running in EKS obtain AWS permissions?
-   How does an application in a private subnet reach S3 without using a
    NAT Gateway?
-   How does traffic travel from Route 53 through an ALB to an
    application running in EKS?
-   How does GitHub Actions authenticate to AWS without storing
    long-lived AWS credentials?
-   How are secrets delivered to workloads securely?
-   How would you troubleshoot an unhealthy load-balancer target or a
    pod that cannot access an AWS service?

For each scenario, document the architecture, identity/permission flow,
network path, Terraform resources, test performed, and troubleshooting
steps.

------------------------------------------------------------------------

## 6. Suggested repository structure

The structure below is a starting point. Refine it as the implementation
grows.

``` text
enterprise-aws-platform/
├── README.md
├── docs/
│   ├── architecture/
│   ├── decisions/
│   └── troubleshooting/
├── bootstrap/
│   └── terraform-state/
├── environments/
│   ├── dev/
│   └── test/
├── modules/
│   ├── iam/
│   ├── vpc/
│   ├── ec2/
│   ├── s3/
│   ├── load-balancer/
│   └── eks/
├── applications/
│   └── sample-app/
├── kubernetes/
│   ├── manifests/
│   └── argocd/
└── .github/
    └── workflows/
```

Keep secrets, credentials, Terraform state files, and generated
sensitive artifacts out of Git. Commit example variable files only when
they contain safe, non-sensitive values.

------------------------------------------------------------------------

## 7. Project completion criteria

The project is complete when you can:

-   Provision and change the core infrastructure through Terraform.
-   Explain the purpose and configuration of the main AWS resources.
-   Explain how IAM roles, policies, trust relationships, and temporary
    credentials work.
-   Trace network traffic through the VPC and application architecture.
-   Deploy and troubleshoot a containerized application on EKS.
-   Explain how EKS workloads securely access AWS services.
-   Demonstrate an automated CI/CD and GitOps workflow.
-   Demonstrate logging, monitoring, alerting, and selected recovery
    procedures.
-   Discuss security, availability, operational, and cost trade-offs.
-   Walk an interviewer through the architecture and demonstrate the
    implementation in the repository.

------------------------------------------------------------------------

## 8. Cost and security guardrails

This project uses real AWS resources and may incur charges.

Before provisioning: - Set an AWS Budget and billing alerts. - Use a
dedicated learning environment/account where possible. - Use
least-privilege IAM permissions. - Avoid committing credentials,
secrets, or state files. - Review the cost of NAT Gateways, EKS, load
balancers, EC2, and other continuously running resources. - Use
`terraform destroy` for disposable environments when appropriate, while
taking care not to delete shared state or resources still in use. -
Verify cleanup after each exercise. Some resources or data may require
separate deletion or incur ongoing charges.

Never assume that a stopped workload means all related AWS resources are
free.

------------------------------------------------------------------------

## 9. Working plan

The intended preparation window is **December 2026**, with the goal of
completing the capstone by **December 31, 2026**.

The roadmap is a target, not a reason to rush. Prioritize understanding
and working implementations over checking off every service. Continue
suitable job applications and interview preparation alongside the
project.

### Progress tracker

-   [ ] Milestone 1 --- AWS account and Terraform foundation
-   [ ] Milestone 2 --- AWS networking
-   [ ] Milestone 3 --- AWS compute and storage
-   [ ] Milestone 4 --- Load balancing and DNS
-   [ ] Milestone 5 --- Amazon EKS
-   [ ] Milestone 6 --- CI/CD and GitOps
-   [ ] Milestone 7 --- Security and observability
-   [ ] Milestone 8 --- Production readiness

### Project notes

For every milestone, record: - What was implemented. - Terraform
resources and modules used. - Architecture and design decisions. -
Validation commands and test results. - Problems encountered and how
they were resolved. - Cost considerations. - Interview questions and
answers learned.

------------------------------------------------------------------------

## 10. Final outcome

The intended outcome is one cohesive, documented, Terraform-managed AWS
platform---not a collection of disconnected tutorials.

It should demonstrate practical cloud engineering capability built on
existing strengths in DevOps, Kubernetes, Terraform, CI/CD, GitOps, SRE,
and platform engineering.

**Build it. Test it. Break it. Fix it. Explain it.**
