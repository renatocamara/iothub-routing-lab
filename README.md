# IoT Hub message routing lab

A small, disposable lab that reproduces common Azure IoT Hub message routing problems **without any physical device**. A Python script plays the device, custom routes send messages to Event Hubs endpoints, and a consumer shows exactly which endpoint received each message.

Use it to answer questions like:

- Why did messages stop arriving at the built-in `events` endpoint after I added routes?
- Why does my route never match, even though the device sends `ObjectType`?
- What does it look like when a custom endpoint goes unhealthy?

## What gets deployed

```mermaid
flowchart LR
    D["Simulated device<br/>(src/send_messages.py<br/>or az iot device simulate)"] --> H["IoT Hub<br/>(F1 or S1)"]
    H -- "HistoryUpdateMessage v1 + SystemGuid<br/>NewEventMessage v1 + SystemGuid" --> L["ep-listener<br/>(Event Hub: listener)"]
    H -- "HeartbeatRequest + SystemGuid" --> P["ep-hotpath<br/>(Event Hub: hotpath)"]
    H -- "fallback route<br/>(only messages that match no route)" --> E["built-in events"]
    L --> C["src/consume.py"]
    P --> C
    E --> C
```

| Resource | Purpose |
| --- | --- |
| Resource group `rg-iothub-routing-lab-<suffix>` | Holds everything, deleted by the cleanup script |
| IoT Hub `iothub-routing-lab-<suffix>` (F1 by default) | Routing under test |
| Device identity `sim-device-01` | Logical device used by the simulator |
| Event Hubs namespace (Basic) with event hubs `listener` and `hotpath` | Custom routing endpoints |

### Routes

The routes mirror a typical migration: the old routes to `events` are kept but disabled, and new routes send a subset of messages, filtered by `SystemGuid`, to custom endpoints.

| Route | Condition | Endpoint | Enabled |
| --- | --- | --- | --- |
| route-historyupdate-v1-to-events | `ObjectType = 'HistoryUpdateMessage' AND ObjectVersion = '1'` | events | false |
| route-newevent-v2-to-events | `ObjectType = 'NewEventMessage' AND ObjectVersion = '2'` | events | false |
| route-systemcommandresponse-v1-to-events | `ObjectType = 'SystemCommandResponse' AND ObjectVersion = '1'` | events | false |
| route-newevent-v1-to-events | `ObjectType = 'NewEventMessage' AND ObjectVersion = '1'` | events | false |
| route-historyupdate-v1-to-listener | `... ObjectVersion = '1' AND SystemGuid = '<target guid>'` | ep-listener | true |
| route-newevent-v1-to-listener | `... ObjectVersion = '1' AND SystemGuid = '<target guid>'` | ep-listener | true |
| route-heartbeat-to-hotpath | `ObjectType = 'HeartbeatRequest' AND SystemGuid = '<target guid>'` | ep-hotpath | true |
| fallback | messages that match no route | events | true |

The `SystemGuid` values in `scripts/config.ps1` are placeholders (`11111111-...` is the target system, `aaaaaaaa-...` is "some other system"). Override them with `LAB_SYSTEM_GUID` and `LAB_SYSTEM_GUID_OTHER` if you want.

## Prerequisites

- An Azure subscription where you can create resources (a sandbox subscription is ideal)
- [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) with the `azure-iot` extension (the deploy script installs or upgrades it)
- PowerShell 7+ (Windows, macOS, Linux, or Azure Cloud Shell in PowerShell mode)
- Python 3.9+

Only one Free (F1) IoT Hub is allowed per subscription. If you already have one, set `$env:LAB_HUB_SKU = 'S1'`. The Event Hubs Basic namespace has a small hourly cost, so run the cleanup script when you are done.

## Quick start

```powershell
az login
az account set --subscription "<your sandbox subscription>"

# Pick a short unique suffix (lowercase letters and digits) and keep it for the whole session
$env:LAB_SUFFIX = 'abc12'
# Optional: $env:LAB_LOCATION = 'eastus2'

# Python dependencies
python -m venv .venv
.\.venv\Scripts\Activate.ps1          # on Linux/macOS: source .venv/bin/activate
pip install -r src/requirements.txt

# Infrastructure, routing and local .env
.\scripts\01-deploy-infra.ps1
.\scripts\02-configure-routing.ps1
.\scripts\03-export-env.ps1
```

`03-export-env.ps1` writes a `.env` file with connection strings for the Python tools. It is in `.gitignore`, keep it out of source control.

Open a second terminal (same folder, venv activated) and leave the consumer running:

```powershell
python src/consume.py --endpoint all --seconds 300
```

Each received message is printed with the endpoint that delivered it, the routing fields, and where those fields were found (`fields=app` for application properties, `fields=body` for the JSON body).

## Scenarios

### 1. Matched messages disappear from built-in events

```powershell
.\scripts\scenarios\scenario-1-builtin-starvation.ps1
```

The script sends one message per row of the routing table above, with `ObjectType`, `ObjectVersion` and `SystemGuid` as application properties.

Expected result:

| Message | Delivered to |
| --- | --- |
| HistoryUpdateMessage v1, target guid | listener only |
| NewEventMessage v1, target guid | listener only |
| HeartbeatRequest, target guid | hotpath only |
| NewEventMessage v2, target guid | builtin (fallback) |
| SystemCommandResponse v1, target guid | builtin (fallback) |
| HistoryUpdateMessage v1, other guid | builtin (fallback) |
| HeartbeatRequest, other guid | builtin (fallback) |

Why: once any route exists, the built-in endpoint only receives what a route sends to it, plus what the fallback route catches. The fallback route only catches messages that match **no** route. So a reader of `events` stops seeing every message that now matches a custom route.

Fix and compare:

```powershell
.\scripts\scenarios\scenario-1-builtin-starvation.ps1 -ApplyFix   # enables explicit routes to events
.\scripts\scenarios\scenario-1-builtin-starvation.ps1             # listener messages now also reach builtin
.\scripts\scenarios\scenario-1-builtin-starvation.ps1 -Revert
```

A message that matches several routes is delivered to each of their endpoints (once per endpoint), so enabling a route to `events` with the same condition makes the message go to both places.

To send with the CLI simulator instead of Python, add `-UseCli`. It uses `az iot device simulate` with `--properties "ObjectType=...;ObjectVersion=...;SystemGuid=..."`.

### 2. Routing fields in the body instead of application properties

```powershell
.\scripts\scenarios\scenario-2-body-vs-properties.ps1
```

The script adds a route that queries the body (`$body.ObjectType = 'NewEventMessage' AND ...`) and then sends the same message twice with the fields only in the JSON body:

| Step | Message | Expected |
| --- | --- | --- |
| 1 | body only, no `contentType` / `contentEncoding` | does not match the `$body` route; appears on builtin through fallback with `ct=-` |
| 2 | body only, `contentType=application/json`, `contentEncoding=utf-8` | matches the `$body` route; appears on listener with `ct=application/json` |

Also notice that neither message matches the original property based routes: a query on `ObjectType` reads application properties, not the body.

Routing can only evaluate body queries when the message sets content type `application/json` and a UTF content encoding (UTF-8, UTF-16 or UTF-32). With the CLI you set them as system properties (Bash shown, for example Azure Cloud Shell, because passing JSON with quotes from PowerShell to `az` on Windows is error prone):

```bash
az iot device send-d2c-message -n <hub> -d sim-device-01 \
  --props '$.ct=application/json;$.ce=utf-8' \
  --data '{"ObjectType":"NewEventMessage","ObjectVersion":"1","SystemGuid":"11111111-2222-3333-4444-555555555555"}'
```

Remove the extra route with `-Revert`.

### 3. Unhealthy custom endpoint

```powershell
.\scripts\scenarios\scenario-3-unhealthy-endpoint.ps1 -Break     # renews the Send key used by ep-hotpath
.\scripts\scenarios\scenario-3-unhealthy-endpoint.ps1            # sends heartbeats and runs diagnostics
.\scripts\scenarios\scenario-3-unhealthy-endpoint.ps1 -Fix       # updates ep-hotpath with a valid connection string
```

Use `-Break -Method DeleteEventHub` to simulate a missing destination instead of a bad key (`-Fix` recreates it; run `03-export-env.ps1` again afterwards).

Expected result: after some minutes `ep-hotpath` reports `unhealthy` (later `dead`) with a `lastKnownError`, and the heartbeats do not show up anywhere. They are not redirected to `events`, because fallback only handles messages that match no route.

## Diagnostics

```powershell
.\scripts\diagnostics.ps1 -LookbackMinutes 60
```

It prints:

1. **Endpoint health** from the [Get Endpoint Health](https://learn.microsoft.com/rest/api/iothub/iothubresource/getendpointhealth) REST API (called with `az rest`). Statuses: `healthy`, `unhealthy` (IoT Hub is retrying), `dead` (retries exhausted), `degraded`, `unknown` (no traffic yet).
2. **Routing metrics**

   | Metric | Meaning |
   | --- | --- |
   | `d2c.telemetry.ingress.success` | Messages received from devices |
   | `d2c.telemetry.egress.success` | Messages delivered to endpoints |
   | `d2c.telemetry.egress.fallback` | Messages delivered through the fallback route |
   | `d2c.telemetry.egress.orphaned` | Messages that matched no route (fallback disabled) |
   | `d2c.telemetry.egress.dropped` | Messages dropped because the endpoint was dead |
   | `d2c.telemetry.egress.invalid` | Messages incompatible with the endpoint |
   | `d2c.endpoints.egress.builtIn.events` | Messages delivered to built-in events |
   | `d2c.endpoints.egress.eventHubs` | Messages delivered to Event Hub endpoints |

   Metrics can take a few minutes to appear.
3. Current routes and fallback state.

Other useful tools:

- Portal: **IoT Hub > Hub settings > Message routing > Test all routes** lets you paste a body, app properties and system properties and shows which routes match.
- CLI: `az iot hub message-route test` does the same from the command line.
- Diagnostic settings: enable the **Routes** resource log category to see events such as `RouteEvaluationError`, `UndefinedRouteEvaluation`, `EndpointUnhealthy` and `EndpointDead`.

## Cleanup

```powershell
.\scripts\99-cleanup.ps1
```

Deletes the resource group (asks for confirmation, use `-Yes` to skip) and removes the local `.env`.

## Repository layout

```
.
├── scripts/
│   ├── config.ps1                     shared settings (names, SKU, placeholder GUIDs)
│   ├── 01-deploy-infra.ps1            resource group, IoT Hub, device, Event Hubs
│   ├── 02-configure-routing.ps1       endpoints, routes, fallback
│   ├── 03-export-env.ps1              writes .env for the Python tools
│   ├── diagnostics.ps1                endpoint health, routing metrics, routes
│   ├── 99-cleanup.ps1                 deletes the resource group
│   └── scenarios/
│       ├── scenario-1-builtin-starvation.ps1
│       ├── scenario-2-body-vs-properties.ps1
│       └── scenario-3-unhealthy-endpoint.ps1
└── src/
    ├── send_messages.py               simulated device (azure-iot-device)
    ├── consume.py                     reader for builtin, listener, hotpath (azure-eventhub)
    └── requirements.txt
```

## Notes

- Key based endpoints keep the lab simple. In production, prefer identity based authentication for custom endpoints (system or user assigned managed identity with the Azure Event Hubs Data Sender role).
- The consumer uses the `$Default` consumer group. If another reader uses the same group on the same endpoint, partitions are shared and each reader only sees part of the traffic. Use a dedicated consumer group per application when your Event Hubs tier allows it.
- Routed messages are limited to 256 KB.

## References

- [Use IoT Hub message routing to send device-to-cloud messages to Azure services](https://learn.microsoft.com/azure/iot-hub/iot-hub-devguide-messages-d2c)
- [IoT Hub message routing query syntax](https://learn.microsoft.com/azure/iot-hub/iot-hub-devguide-routing-query-syntax)
- [Troubleshoot message routing](https://learn.microsoft.com/azure/iot-hub/troubleshoot-message-routing)
- [Create and delete routes and endpoints by using the Azure CLI](https://learn.microsoft.com/azure/iot-hub/how-to-routing-azure-cli)
- [az iot hub message-route](https://learn.microsoft.com/cli/azure/iot/hub/message-route) and [az iot hub message-endpoint](https://learn.microsoft.com/cli/azure/iot/hub/message-endpoint)
- [az iot device simulate / send-d2c-message](https://learn.microsoft.com/cli/azure/iot/device)
- [Monitoring Azure IoT Hub data reference](https://learn.microsoft.com/azure/iot-hub/monitor-iot-hub-reference)
- [Iot Hub Resource: Get Endpoint Health](https://learn.microsoft.com/rest/api/iothub/iothubresource/getendpointhealth)
- [Choose the right IoT Hub tier](https://learn.microsoft.com/azure/iot-hub/iot-hub-scaling)
