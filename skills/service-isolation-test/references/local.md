# Local path: proxymock on this machine and in CI

Read on demand from `SKILL.md`, after the questions in step 2. Check flags with
`proxymock <command> --help` instead of guessing.

## 1. Record

An existing recording must have inbound requests for this service and every
dependency in the table, including startup calls, which most cluster captures
miss. Otherwise make a new one, following
[record-traffic](../../record-traffic/SKILL.md) with these additions:

- Migrate and seed throwaway backends **before** recording. A backend that is
  another service needs its own backends and seed data.
- Start with an empty home, temp and cache directory, or a cached download
  will be missing from the recording.
- Start the service with a cleared environment plus its own settings and the
  proxy and certificate settings proxymock adds.
- Keep recording until each background loop has run once. If the service
  consumes messages, publish a few. Keep health probes off the recording port.

Wiring that commonly goes wrong:

- Databases and other non-HTTP protocols ignore proxy settings, and many HTTP
  clients skip the proxy for `localhost`. Give each such backend a
  `--map <port>=<protocol>://<host>:<port>`, the same for recording and
  mocking, and point the service at the mapped port. A Kafka broker must also
  advertise that port.
- If the service itself serves TLS, proxymock needs its certificate and key to
  record inbound requests. Put a test pair, valid for the host your client
  calls, in a folder under `$SPEEDSCALE_HOME/certs/`. Without it, requests
  succeed but are not recorded, with no warning.
- Record gRPC, protobuf and other binary bodies with `--out-format json`. The
  default format can corrupt them.

Before going on, confirm the recording has every request you sent and pairs
for every dependency.

## 2. Replay in isolation

1. Stop every real backend.
2. Start the service under `proxymock mock --no-passthrough` with the
   recording.
3. Replay the inbound requests at the service's own port and compare status
   **and** body.
4. Keep one good replay as a baseline, and explain every way it differs from
   the recording. Gate later replays with `--baseline <dir>
   --fail-on-new-mismatch`. The default comparison skips a field that varies
   between recorded calls to one endpoint, so it misses real changes there. If
   a clock or random field still fails this gate, have the script excuse that
   field by name from `replay-verdict.json`.
5. Also fail when:
   - fewer requests were replayed than recorded;
   - the mocks report a miss or a passthrough (`responder-counts.json` in the
     mock output);
   - a mocked call has a `matchTier` tag. It was not recorded as sent, and got
     a similar call's answer. Excuse only calls that carry a new ID or the
     current time.

A consumed message has no response to compare, so check that it causes the
same backend calls as when recorded.

## 3. Prove nothing gets out

A client that skips the proxy can still reach a real system. List the
service's open connections during the replay (`lsof -nP -i -a -p <pid>`, or
`ss -tnp` on Linux) and confirm that none leave this machine.

For the repeatable check, if anything depends on the current time, also pass
with the service's clock weeks ahead, or on a later day.

## 4. Make it runnable

Leave one script in the service's directory, in the style of the repository:

- `record`: rebuild the recording and baseline from nothing, throwaway
  backends included;
- `run`: start the service the way the recording was made;
- `test`: build, mock, replay, and exit nonzero on any failure.

If the user wants CI, add a job that runs `test` when the service or its
shared code changes. Copy the install and sign-in steps from an existing
proxymock job or from `proxymock ci init github --dry-run` (or `gitlab`), but
not the replay step: by default it lets unrecorded calls through and passes a
changed body. The job needs `SPEEDSCALE_API_KEY` as a secret. Keep run output
out of git.
