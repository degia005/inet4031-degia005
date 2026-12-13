# ML & AI Track: Architecture

## The problem in my own words

Priya's six Support Desk agents read every new ticket by hand and guess how urgent it is, because a ticket only has a title and a status. So a serious incident can sit unread behind ten routine ones. Done, for me, means a small service that suggests a category and a severity (with a confidence) from the title, that beats a dumb baseline, and that runs in my k3s cluster behind its own NetworkPolicy. It's advice for a person, never an automatic action.

## Diagram

```mermaid
flowchart LR
  pc[My PC] -- "wsl -d Ubuntu-26.04" --> vm
  subgraph vm[Ubuntu 26.04 in WSL2, single-node k3s]
    web[web pod, app=web] --> db[(db pod, tickets)]
    web -- "allowed, TCP 5001" --> infer[ml-infer pod, app=ml-infer]
    other[any other pod] -. "blocked" .-x infer
  end
  gh[GitHub master] -- "Deploy gate, then week-7/deploy.sh" --> vm
```

`ml-infer` runs the `ml-ai-infer:v1` image (built from `service/`, imported into k3s). The Deployment, the Service (port 9290 to 5001) and the NetworkPolicy are all in `week-5/ml-infer.tf`, so they go through a pull request, the Deploy gate and `deploy.sh` like everything else.

## Data decision: labels live in files, not in the database

The labeled data is in `data/incidents.csv` instead of new columns in the `tickets` table. The training data has to be fake, so I kept it away from the real table, nothing in `db.tf` had to change, and the file comes back byte for byte from `generate_data.py --seed 4031`.

## How the labels are made

- **Category (5):** Network, Devices, Access, Vehicles, Shipments, based on what the title is about (wifi is Network, a scanner is Devices, a badge reader is Access, a forklift is Vehicles, a manifest is Shipments).
- **Severity (4):** Low, Medium, High, Critical, based on the problem words ("question" is Low, "is slow" is Medium, "won't connect" is High, "down for the whole depot" is Critical).
- To make it harder, about 12% of titles mention a second subject and about 7% of rows get a wrong label on purpose, since real people mislabel tickets too.

## Model

TF-IDF plus logistic regression, one model per target, on an 80/20 split with `random_state=4031`, compared to a baseline that always guesses the most common label. Severity accuracy is 0.956 against 0.334 for the baseline. On 20 titles I wrote with new wording (`data/hard-test.csv`), it gets the category right on 13 of 20 (0.65) and the severity on 7 of 20 (0.35), so the big number mostly shows it learned my templates.

## Request and response

```text
POST /predict  {"title": "Handheld scanner at Depot 4 will not sync"}
-> {"category": "...", "severity": "...", "confidence": {"category": 0.9, "severity": 0.8}, "advisory": true, "model_version": "v1"}
GET /health    -> {"status": "ok", "model_version": "v1"}
```

An empty title gets HTTP 400. The models load once at startup, so answers are fast (slowest of 10 runs: 1.7 ms).

## Who can call it

The NetworkPolicy `ml-infer-clients` only lets pods labeled `app: web` in, on TCP 5001. My cluster has no default-deny, so without it any pod could call the service. The test pod `blocked-client` times out and the web pod still gets an answer (`evidence/netpol-blocked.txt`). Traffic from the node itself isn't filtered, since k3s lets the node through, so the blocked test has to run from a pod. The readiness probe runs inside the container, so the policy can't block it.

## Memory and image

`ml-infer` requests 128Mi and is limited to 256Mi, and it's the only pod I added, so that's 256Mi of the 512Mi budget. Running, it uses about 94Mi. The image is 578 MB, from `python:3.14-slim` with only the packages in `requirements.txt`, running as user 10001.

## One wrong prediction and what I learned

"Forklift hydraulics leaking so it got pulled from service" comes back as Vehicles, which is right, but Low severity at only 0.53 confidence, when by my rules it's High. It knows "forklift" but it never saw "hydraulics" or "pulled from service", so it guessed. What I took from it is that the model learned my wording, not what actually makes something urgent, and the bad case is exactly this one, a real problem marked Low. That's why the answer shows the confidence and is advisory only. If I kept going I'd add more wording to the generator and retrain as `v2`.

## What I changed and why

- Added the inference service as its own pod instead of changing the app, so the Week 4 to 10 stack runs the same as before.
- Put it in OpenTofu (`week-5/ml-infer.tf`) with the same hardening as `web.tf`, so the security scan in the gate checks it.
- Added a NetworkPolicy so only web can call it.
- Kept the labels in a CSV instead of changing the database.
- Didn't wire the app to call it yet, since it's only right on about a third of new severities.
