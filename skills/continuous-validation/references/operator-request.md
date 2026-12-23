# Template: the operator install request

Read from [cluster.md](cluster.md) step 2 when nobody in the session can
install the operator. Fill this in and save it as
`proxymock/OPERATOR-INSTALL.md`, then give the user a two-line message to send
to whoever runs the cluster, pointing at that file. Fill every `<...>` from
`proxymock/VALIDATION.md`, the deployment config and the app host the CLI is
signed in to; do not ask the user for what the repository says.

When the repository holds the cluster's GitOps config (Argo CD Applications,
Flux HelmReleases, a `charts/` or `infra/` directory that installs other
charts), also draft the same install there as a change for the DevOps team to
review: a HelmRelease or Application for chart `speedscale/speedscale-operator`
with the values below and `apiKeySecret` pointing at a Secret their secret
manager creates. Show the diff; do not commit it.

Keep the request short and complete. A DevOps engineer should be able to do it
without opening Speedscale's docs, and decline it with a reason if it does not
fit their cluster.

```markdown
# Request: install the Speedscale operator in <cluster>

**Why:** to replay recorded traffic against <workload> in <namespace> on a
schedule and grade each build before it ships. The team already runs this
check locally and in CI (proxymock/VALIDATION.md); the cluster adds Kubernetes
health, coverage of production traffic and a trend across builds.

**What it installs** (Helm chart `speedscale/speedscale-operator`, namespace `speedscale`):
- the `trafficreplays.speedscale.com` CRD
- operator, forwarder and inspector Deployments
- mutating and validating webhooks, scoped by namespace selector if you prefer
- with eBPF capture on: a `speedscale-nettap` DaemonSet with `BPF`, `PERFMON`,
  `SYS_ADMIN`, `SYS_PTRACE`, `SYS_RESOURCE` (set `ebpf.enabled: false` to skip
  it; capture then needs a sidecar per workload)
- a ClusterRole with get/list/watch/patch on workloads, limited to
  `namespaceSelector` if set

**What it does to <workload>:** during each scheduled replay the operator
restarts it so its outbound calls are answered by mocks and sends it recorded
requests. Schedule: <cadence>, at a quiet hour. No other workload is restarted.

**Permissions to install:** create on CRDs, ClusterRoles, ClusterRoleBindings,
webhook configurations, and namespaced ConfigMap, Deployment, Job, Role,
RoleBinding, Service, Secret, ServiceAccount, DaemonSet.

**Steps** (about 10 minutes):

1. Get the Speedscale API key from <the user's name or team> through your
   secret manager. It is never in this file.
2. Create the Secret:
   `kubectl create namespace speedscale`
   `kubectl -n speedscale create secret generic speedscale-apikey --from-env-file=<file>`
   The file holds two lines, `SPEEDSCALE_API_KEY=<key>` and
   `SPEEDSCALE_APP_URL=<app host>`, so the key is not on a command line.
   Delete the file afterwards.
3. Check the cluster (read-only): `speedctl check operator --pre -n speedscale`
4. Save this as `speedscale-values.yaml`:

       apiKeySecret: speedscale-apikey
       clusterName: <cluster name as it should appear in Speedscale>
       appUrl: <app host>
       deployDemo: ""
       ebpf:
         enabled: <true if nodes are x86_64 kernel >= 5.15 or arm64 >= 6.0, else false>
       <platform block for EKS/GKE/AKS, if any>

5. Install:
   `helm repo add speedscale https://speedscale.github.io/operator-helm/`
   `helm upgrade --install speedscale-operator speedscale/speedscale-operator -n speedscale --create-namespace -f speedscale-values.yaml --wait --timeout 10m`
6. Verify: `speedctl check operator -n speedscale` ends "All checks were successful".

**Undo:** `helm -n speedscale uninstall speedscale-operator && kubectl delete namespace speedscale`.

**Tell us when done**, with the `clusterName` you used.
Reference: https://docs.speedscale.com/reference/helm/
```

Take the platform block and the eBPF decision from
[`install-speedscale`](../../install-speedscale/SKILL.md)'s operator
reference when you can tell the provider from the repository; otherwise leave
the line for the DevOps engineer with a note that the chart reference lists them.
