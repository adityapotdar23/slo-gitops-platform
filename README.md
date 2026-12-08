# SLO-Gated GitOps Platform with Progressive Delivery on AWS EKS

A cloud-native deployment platform that combines GitOps, progressive delivery, Prometheus observability, and SLO-based automated rollback.

## 1. Project Overview

This project demonstrates how to deploy microservices to Amazon EKS using GitOps while protecting production traffic through canary deployments and automated SLO analysis.

The platform uses ArgoCD to continuously reconcile Kubernetes resources from Git, Argo Rollouts to manage progressive delivery, Prometheus to collect application metrics, and Sloth to define and generate service-level objective (SLO) recording and alerting rules.

Before promoting a new application version, Argo Rollouts evaluates canary-specific availability and latency metrics. If the canary violates the configured thresholds, the rollout is aborted and traffic remains on the stable version.

## 2. Architecture

### Technology Stack

| Component | Technology | Responsibility |
|---|---|---|
| Cloud | AWS | Infrastructure hosting |
| Container orchestration | Amazon EKS | Kubernetes platform |
| Infrastructure as Code | Terraform | AWS infrastructure provisioning |
| Containerization | Docker | Application packaging |
| Package management | Helm | Kubernetes application deployment |
| GitOps | ArgoCD | Continuous reconciliation |
| Progressive delivery | Argo Rollouts | Canary deployment and rollback |
| Traffic management | AWS ALB | Weighted traffic distribution |
| Monitoring | Prometheus | Metrics collection and querying |
| SLO management | Sloth | SLO recording and alerting rules |
| Application | Python, FastAPI | Demo microservice |

### Deployment Flow

1. Developer updates application code and pushes changes to Git.
2. Docker image is built and pushed to Amazon ECR.
3. Helm values are updated with the new application version.
4. ArgoCD detects the Git change and synchronizes Kubernetes resources.
5. Argo Rollouts starts a canary deployment.
6. AWS ALB distributes traffic between stable and canary versions.
7. Prometheus collects application metrics.
8. Argo Rollouts queries Prometheus to evaluate canary availability and latency.
9. The canary is promoted if the analysis succeeds or aborted if it fails.

## 3. Infrastructure

The infrastructure is provisioned using Terraform.

- AWS region: `ap-south-1`
- EKS cluster: `slo-gitops-dev`
- Container registry: Amazon ECR
- Kubernetes workloads deployed in a single Availability Zone for cost optimization.
- Application and monitoring components run on Kubernetes.

## 4. GitOps Deployment

Helm charts define the application deployment, Services, and configuration.

ArgoCD continuously reconciles the desired state from Git with the actual Kubernetes cluster state.

This provides:
- Version-controlled deployment configuration.
- Declarative infrastructure and application management.
- Automated synchronization.
- Reproducible deployments.

## 5. Progressive Delivery with Argo Rollouts

The application uses a canary deployment strategy.

The rollout progressively increases canary traffic through configured weights:

- 5%
- 25%
- 50%
- 100%

At configured stages, Argo Rollouts pauses and executes Prometheus-based analysis before proceeding.

AWS ALB traffic routing is managed through Argo Rollouts using stable and canary Kubernetes Services.

## 6. SLO Monitoring with Prometheus and Sloth

Two service-level objectives are configured.

| SLO | Objective | Error budget |
|---|---:|---:|
| Request availability | 99.9% | 0.1% |
| Request latency under 300 ms | 95% | 5% |

Sloth generates Prometheus recording and alerting rules for:
- SLI error ratios.
- Error-budget ratios.
- Current burn rates.
- Period burn rates.
- Remaining error budget.

Prometheus collects application metrics, including:

- `http_requests_total`
- `http_request_duration_seconds_count`
- `http_request_duration_seconds_bucket`

The application also exposes its version and Rollouts pod-template hash as metric labels.

**Important design distinction:** Sloth's current SLO rules aggregate service-wide traffic, while Argo Rollouts uses separate PromQL expressions filtered by `pod_template_hash` to evaluate the canary revision independently.

## 7. SLO-Gated Canary Analysis

The Argo Rollouts AnalysisTemplate evaluates two canary-specific metrics.

### Availability

Calculates the ratio of HTTP 5xx requests to total requests over a five-minute rate window.

- Success condition: error ratio below 0.1%.
- Failure condition: error ratio greater than or equal to 0.1%.

### Latency

Calculates the proportion of requests exceeding 300 ms.

- Success condition: violation ratio below 5%.
- Failure condition: violation ratio greater than or equal to 5%.

Analysis runs execute at configured rollout stages. A failed analysis causes Argo Rollouts to abort the canary rollout.

## 8. Failure Injection and Automated Rollback Demonstration

A controlled failure-injection mechanism was added to the FastAPI application.

The behavior is controlled using a Helm value:

`failureSimulation`

When enabled, the application returns HTTP 500 for order API requests while keeping its health and readiness endpoints operational.

### Experiment: v8 to v9

| Property | Stable | Canary |
|---|---|---|
| Application version | v8 | v9 |
| Failure simulation | Disabled | Enabled |
| Order API behavior | HTTP 200 | HTTP 500 |

### Observed Results

During the v9 canary experiment:

- Traffic was generated through the AWS ALB.
- v9 returned HTTP 500 responses.
- Prometheus collected metrics tagged with the canary pod-template hash.
- Argo Rollouts evaluated the availability analysis.
- The canary availability error ratio reached 1.0 (100%).
- The configured failure threshold was 0.001 (0.1%).
- Availability analysis failed.
- Latency analysis passed because the injected failures did not introduce artificial latency.
- Argo Rollouts aborted the deployment and retained v8 as stable.

The AnalysisRun recorded:

`Metric "availability-error-ratio" assessed Failed`

The experiment successfully demonstrated automated rollback based on canary-specific Prometheus metrics rather than Kubernetes liveness or readiness probe failures.

## 9. Key Engineering Decisions

**Separate service-level SLO monitoring from canary analysis**

Sloth manages service-wide SLO recording and alerting rules. Argo Rollouts uses pod-template-hash-filtered queries to evaluate individual canary revisions.

**Use ALB traffic routing**

Traffic distribution is managed through AWS ALB weighted target groups, allowing stable and canary versions to receive controlled proportions of traffic.

**Use failure injection rather than breaking application health**

The failure simulation affects business API requests without intentionally making the pod unhealthy. This isolates the SLO-based rollback mechanism.

**Keep infrastructure cost-conscious**

The project uses a single Availability Zone and a minimal EKS setup for demonstration purposes.

## 10. Future Improvements

- Add explicit no-traffic handling to canary analysis.
- Introduce canary-specific recording rules where appropriate.
- Add Alertmanager notification routing.
- Add latency-based failure-injection experiments.
- Improve automated testing and deployment validation.
- Add dashboards and operational runbooks.

## 11. Key Learning Outcomes

- GitOps workflows using ArgoCD.
- Canary deployments using Argo Rollouts.
- AWS ALB traffic splitting and Kubernetes Service integration.
- Prometheus metric instrumentation and PromQL.
- SLOs, SLIs, error budgets, and burn rates.
- Automated rollback based on application reliability metrics.
- Infrastructure provisioning using Terraform.

---

**Project highlight:** Successfully implemented and demonstrated an SLO-gated canary deployment on Amazon EKS, where a simulated v9 application failure caused Prometheus-based availability analysis to fail and Argo Rollouts to automatically retain the healthy v8 release.

![alt text](image.png)
