# Cluster path: Speedscale cloud and Kubernetes

Read on demand from `SKILL.md`, after the questions in step 2. Speedscale cloud
tells the operator to restart the workload with a responder that answers its
backends, and a generator replays the recorded requests at it. The report lands
in the dashboard.

A cluster replay is **not isolated by default**. Three things look like a
pass and are not; the steps below close each one:

| Trap | What happens |
| --- | --- |
| The built-in `regression` config | Passes a changed value, and sends a call the mocks cannot answer to the real backend |
| A host that is not in the recording | Is not redirected at all. The service reaches the real one, and the report does not show it |
| `proxymock cloud replay --wait` | Exits 0 when the replay missed its goals |

## 1. Prepare the namespace

Check the operator with `speedctl infra inspectors` (the cluster is listed).
If it is missing, use [install-speedscale](../../install-speedscale/SKILL.md),
or have it write the request for whoever runs the cluster. Say the kube
context before changing anything.

Use two places, so that nothing real is in reach of the test:

- **Where you record:** the service with safe backends.
- **Where you test:** a namespace with only the service, its Service object,
  and made-up credentials. Keep the same backend addresses in its
  configuration as where you recorded, so the calls match. The service may
  crash until the replay starts: with the mocks in place it comes up, even when
  it needs a database to start.

A short address such as `db` may be recorded as
`db.<recording namespace>.svc.cluster.local`. Leave the service's setting as it
is: the mocks answer the short name too.

## 2. Record

Use the snapshot the user named if it covers the dependency table. Otherwise
follow [record-traffic's cluster steps](../../record-traffic/references/cluster-mode.md).
Turn capture off afterwards. Four things decide whether the recording is usable:

- **Start from freshly seeded backends every time.** A service skips background
  work its database says is already done, so a second recording against used
  data lacks calls that the test will make.
- **Catch the startup calls.** Capture attaches a few seconds after the
  container starts and misses connections opened before that. A restart with
  capture on is not enough for a service that starts quickly. Compare the
  recording with the dependency table. If a startup call is missing, change the
  container's command, for the recording only, so that the service starts, is
  paused at once, and carries on when capture is in place. `<binary>` is the
  path of the service's own program, and the image needs a shell:

  ```bash
  sh -c '<binary> <args> & p=$!
    until [ "$(readlink /proc/$p/exe)" = <binary> ]; do :; done
    kill -STOP $p; sleep 15; kill -CONT $p; wait $p'
  ```

  Sleeping before the start does not work: capture does not follow a process
  that begins after it attached.
- **`--ignore-ports` works in both directions.** Ignoring the health check's
  port also drops calls to a backend on the same port number.
- **Keep the cluster's own credentials out.** A service that calls the
  Kubernetes API sends its service account token, and the token is recorded.
  Set `automountServiceAccountToken: false`, and mount made-up files if the
  service needs them to start.

Pull the recording into a directory that holds nothing else, because the push
in step 4 takes everything in it:

```text
<service>/isolation/
  recording/     the pulled traffic: one directory per host
  blueprints/    sql-keys.json and any other mock tuning
```

If the service speaks gRPC and `proxymock version` is v2.5.1653 or older, do not
push the Markdown files that a pull writes: some protobuf bodies cannot be
rebuilt from them. Upgrade proxymock, or pull with
`proxymock cloud pull snapshot <id> --repository` instead, and write each line
of `~/.speedscale/data/snapshots/<id>/raw.jsonl` to its own `.json` file under
`recording/`.

Check that `recording/` has every request and every dependency in the table:

```bash
proxymock cluster replay prepare --in <service>/isolation/recording
```

## 3. Write the test config

```bash
proxymock test-config new <service>-isolation --from regression
```

Change these parts of `proxymock/testconfigs/<service>-isolation.json`, and
keep the rest:

```json
{
  "rules": [
    {"metricName": "passAssertPct", "type": "TOO_LOW", "value": 100, "action": "ALERT"},
    {"metricName": "noMatchCount", "type": "TOO_HIGH", "value": 0, "action": "ALERT"},
    {"metricName": "passthroughCount", "type": "TOO_HIGH", "value": 0, "action": "ALERT"}
  ],
  "assertionGroups": [{"configs": [
    {"type": "httpStatusCode"},
    {"type": "httpHeaders", "config": {"headers": "Content-Type"}},
    {"type": "httpResponseContentType"},
    {"type": "httpResponseBody"}
  ]}],
  "responder": {"numReplicas": 1, "passthrough_mode": false}
}
```

Then run `proxymock test-config compile <service>-isolation`. It leaves out
values that are zero or false, so `passthrough_mode` not being in its output is
right.

- Do not start from `standard`: it compares every header, so `Date` fails each
  run.
- Excuse a field that changes on every run with
  `"config": {"ignore": "<field>"}` on `httpResponseBody`. It matches anywhere
  in a field's path, so give the fullest path you can. A protobuf body has
  field numbers for names: copy the path from the failed assertion, such as
  `1:LEN.5:LEN.1:LEN`.
- Excuse it on that endpoint only. Give the endpoint its own assertion group,
  with the same four assertions, and keep it out of the general group by adding
  the same filter there with `"include": false`:

  ```json
  {"filter_expression": {"conditions": [{"filters": [
     {"include": true, "operator": "CONTAINS", "detected_location": "/orders/create"}]}]},
   "configs": [ ... ]}
  ```

  Then check in the report that every request still has a status and a body
  assertion. A filter that matches nothing checks nothing, and passes.
- `sqlOutput` does not apply: it compares a real database's answers.

## 4. Pin the snapshot

```bash
proxymock cloud push snapshot --in <service>/isolation --name <service>-isolation
```

Pass the `isolation/` directory itself, so that the recording, its blueprints
and nothing else are pushed. Wait for the snapshot with
`speedctl wait snapshot --timeout 5m <id>`: a replay started sooner is refused
with "no recorded outbound traffic".

Keep the snapshot ID in the repository and replay that ID every time. Push again
only when the recording or the mock tuning changes. The test config needs no
push: the replay in step 6 sends the workspace's copy.

## 5. Block everything else

Turning passthrough off covers only hosts that are in the recording. Block the
rest with the network. Adjust the labels, and the DNS and Speedscale
namespaces, to the cluster:

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: isolation-egress, namespace: <test namespace>}
spec:
  podSelector: {matchLabels: {app: <service>}}
  policyTypes: [Egress]
  egress:
  - to: [{namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: kube-system}}}]
    ports: [{port: 53, protocol: UDP}, {port: 53, protocol: TCP}]
  - to: [{podSelector: {}}]
  - to: [{namespaceSelector: {matchLabels: {kubernetes.io/metadata.name: speedscale}}}]
```

It allows the whole test namespace, which is why no real backend may run there.

**Check that it blocks.** Some clusters, minikube's default among them, accept
a policy and ignore it. Try one of the service's real hosts from a pod the
policy selects, and run the same command without the label to show that the
host is reachable otherwise:

```bash
kubectl --context <context> -n <test namespace> run canary --rm -i --restart=Never \
  --labels=app=<service> --image=busybox -- \
  sh -c 'nc -z -w 5 <real host> <port> && echo REACHED || echo BLOCKED'
```

The label also puts the pod behind the service's Service for a moment, so do
not run it during a replay. If it prints `REACHED`, the cluster does not
enforce policies. Say so, and do not call the test isolated: use a cluster that
does, or the local path.

## 6. Run it

Deploy the build under test to the test namespace. If a replay ran there just
before, wait until its `speedscale-` pods are gone. Then start the replay and
wait for it in two steps:

```bash
report=$(proxymock cloud replay --cluster <cluster> -n <test namespace> \
  --workload <workload> --snapshot-id <pinned id> \
  --test-config <service>-isolation --build-tag <build> -o json | jq -r .reportID)
proxymock cloud replay status "$report" --wait --timeout 10m
```

The second command decides the result. Exit 0 is a pass, 1 is missed goals, and
**anything else is a failure too**: a service that cannot start stays in
`Initializing`, and the wait ends with 124, 4 or 5. Then cancel the replay, or
it carries on, can pass later against a repaired service, and leaves its pods
in the way of the next one:

```bash
speedctl infra cancel-replay "$report" --cluster <cluster>
kubectl --context <context> -n <test namespace> delete trafficreplays.speedscale.com --all
```

The delete takes every replay in the namespace, so run it only in one that
holds nothing but this test.

**A pass is not enough.** When no recording has the values a SQL statement was
sent with, the mocks answer it from another recording of the same statement and
count a HIT, so a query for the wrong row meets all four goals. Such calls have
a `matchTier` tag. After exit 0, list them:

```bash
dir=$(mktemp -d)
(cd "$dir" && proxymock cloud pull report "$report" --no-out)
find "$dir" -name responses.jsonl -exec \
  jq -r 'select(.tags.matchTier) | .location' {} + | sort | uniq -c
```

Fail if the report has no `responses.jsonl`, or if the list holds anything but
the calls you excuse. Excuse a statement, by its text and count, only when it
carries a new ID or the current time, such as the insert of a create request.

Give the user the report link. Read a failure with
[analyze-replay-report](../../analyze-replay-report/SKILL.md).

`proxymock cluster replay start` runs the same replay through the kubeconfig
without storing it in the cloud. Use it for quick tries only: its result left
out the two mock goals when this was written, so it is not the gate.

## 7. Prove it

How to do the checks of `SKILL.md` step 4 here:

- **Changed response, dead service:** deploy a build or a setting that breaks
  it, run step 6, then put it back. Let each replay end, or cancel it, before
  changing the workload again.
- **Missing mock:** copy `isolation/`, delete one dependency's files for one
  call, push it as its own snapshot, and replay that. `noMatchCount` must fail.
- **Nothing gets out:** the canary in step 5 prints `BLOCKED`.
- For SQL, also deploy a build that looks up a wrong value. The goals still
  pass, so the `matchTier` list in step 6 must fail it. If that list is the
  same as in a good run, the blueprint did not reach the snapshot (step 4).

## 8. Make it runnable

Leave one script in the service's directory, in the style of the repository,
that deploys the build, runs step 6 with its `matchTier` check, cancels on a
timeout and exits nonzero on any failure. Keep the snapshot ID, the test config,
the blueprints and the network policy in the repository. Commit the recording
only if it holds nothing private.

If the user wants CI, the job needs `SPEEDSCALE_API_KEY` as a secret and rights
to deploy to the test namespace. Only one replay can use the workload at a
time, so let jobs queue, or give each its own namespace.
