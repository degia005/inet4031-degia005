# RUNBOOK: ml-infer

Run these in Ubuntu (WSL2) from the repo root with `export KUBECONFIG=$HOME/.kube/config`. To bring everything up on a fresh Ubuntu, use "How to run this" in the top-level README.

## What's running

- Deployment `ml-infer` (label `app=ml-infer`), image `ml-ai-infer:v1`, limits 500m CPU and 256Mi memory
- Service `ml-infer` on port 9290, NetworkPolicy `ml-infer-clients` (only `app=web` on 5001)
- All three are in `week-5/ml-infer.tf`. The image is built from `capstone/ml-ai/service/` and has to be imported into k3s.

## Check it

```bash
kubectl get pods -l app=ml-infer
IP=$(kubectl get service ml-infer -o jsonpath='{.spec.clusterIP}')
curl -s -X POST http://$IP:9290/predict -H 'Content-Type: application/json' -d '{"title":"VPN down for the whole depot"}' | jq
```

If that doesn't answer from Ubuntu, run `kubectl port-forward service/ml-infer 9290:9290` in its own terminal and use `http://127.0.0.1:9290`.

## Ship a new model

1. Retrain from `capstone/ml-ai/` with `train.py`, and only keep it if severity accuracy is still 0.80 or higher.
2. Build a new tag and import it before the pull request:
   ```bash
   docker build -t ml-ai-infer:v2 -f capstone/ml-ai/service/Dockerfile capstone/ml-ai
   docker save ml-ai-infer:v2 -o /tmp/infer.tar && sudo k3s ctr images import /tmp/infer.tar && rm /tmp/infer.tar
   ```
3. Change the image in `week-5/ml-infer.tf` to `v2`, open a PR, merge after the 3 checks pass, then run `./week-7/deploy.sh`.

## Roll back

Revert the merge commit through a PR (`git revert -m 1 <merge-commit>`). The old tag is still in k3s, so it goes right back.

## If something's wrong

| Problem | Fix |
|---|---|
| `ErrImageNeverPull` or `ImagePullBackOff` | The tag was never imported into k3s, run the `docker save` and `k3s ctr images import` lines |
| `OOMKilled` | Check `kubectl top pod -l app=ml-infer`, raise the limit by PR but stay under 512Mi total |
| Pod stuck at 0/1 | `kubectl logs deploy/ml-infer` |
| Web can't reach it | Check the pod has `app=web` with `kubectl get pods --show-labels` |
| `deploy.sh` says BLOCKED | Read `cd week-5 && tofu plan` before applying anything by hand |
| The deploy fails with "context deadline exceeded" on WSL2 | The Prometheus node exporter pod can't start because `/` isn't a shared mount. Run `sudo mount --make-rshared /` and let the deploy try again |
| k3s stuck on "Starting k3s" in WSL2 | WSL dropped to its fallback network mode (`wslinfo --networking-mode` says `consomme`), where 127.0.0.1 doesn't reach k3s. Put `bind-address: <this machine's IPv4 address>` in `/etc/rancher/k3s/config.yaml`, run `sudo systemctl restart k3s`, and use the same address in the `server:` line of `~/.kube/config` |

## Database won't come back after being off

This happened to me after my old VM sat off for about 11 days. `ml-infer` doesn't need the database, but web does. In order:

1. `sudo systemctl restart k3s`, then wait for the node to be Ready
2. `kubectl delete pod -l app=db`, then `kubectl delete pod -l app=web` once db is 1/1
3. If Postgres still won't start, restore the newest backup with `./week-9/restore.sh ~/backups/<file>` (see the Week 9 README)
