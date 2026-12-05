# Template: proxymock/VALIDATION.md

Copy this to `proxymock/VALIDATION.md` at the end of phase 1 and fill in every
field from the codebase and the run. Write `unknown` rather than guess. Never
put a key, password or token in it.

```markdown
# Continuous validation: <service>

Set up by the continuous-validation skill. Phase: 1 (local) on <date>.

## The service
- Starts with: `<command>` on port <port>, healthy at <health endpoint>
- Needs: <environment variables, without values>
- Calls: <host or database, and the config key that points at it>, ...
- Contract: <path to OpenAPI document or .proto files, or none>
- Deployed by: <Helm chart / manifests path, namespace and workload name, or unknown>

## The recording
- Path: <proxymock/recorded-... or proxymock/snapshot-...>
- Source: <Speedscale snapshot <id> / bootstrapped on <date> from <load test, collection, spec or code: name the files> / recorded locally on <date> by <how traffic was driven>>
- Fabricated: <yes when bootstrapped: the requests were written or generated, the responses are real>
- Ports mapped for mocking: <--map flags>

## The gate
- Command: `proxymock/validate.sh`
- Test config: `proxymock/testconfigs/validate-<service>.json`, blocking: <families and floors>
- Runs: <pipeline file and job>, on <every change / nightly at ...>
- CI secret: SPEEDSCALE_API_KEY
- First run: <verdict, score, letter per family>

## Not graded yet
- Runtime health, Trend, Coverage: need the Speedscale operator in a cluster (phase 2)
- <family>: <the one thing it needs>

## For phase 2
- Cluster: <name if known>; operator installed: <yes / no / unknown>
- Namespace and workload to replay against: <from the deployment config>
- Push before the first cloud replay: the test config, and the recording if Speedscale has no capture of this service yet
```
