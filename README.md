# INET 4031, Dane DeGiacomo

This is my INET 4031 repo. Everything runs on Ubuntu 26.04 in WSL2 on my PC, on a single-node k3s cluster, and the cluster only changes through OpenTofu and my deploy script. It ran on a VirtualBox VM until the last week, when Windows kept forcing Hyper-V on and VirtualBox slowed to a crawl, so I moved it to WSL2. The `week-3` to `week-10` folders are the labs and each one has its own README. `capstone/ml-ai/` is my capstone for the Machine Learning and AI track.

## Capstone: Machine Learning and AI track

At Harborlight, the Support Desk agents read every ticket by hand and guess how urgent it is, because a ticket only has a title and a status. So I built a small scikit-learn service that reads a ticket title and suggests a category and a severity, with a confidence for each. It's only a suggestion (every answer says `"advisory": true`), it's trained only on fake data from my own generator, and it runs as its own pod, `ml-infer`, with memory limits and its own NetworkPolicy. More detail is in [`ARCHITECTURE.md`](capstone/ml-ai/ARCHITECTURE.md) and how to run it day to day is in [`RUNBOOK.md`](capstone/ml-ai/RUNBOOK.md).

### Where it stands

| # | Success criterion | Status | Evidence (in `capstone/ml-ai/`) |
|---|---|---|---|
| 1 | 5,000+ labeled incidents, 4+ categories, 3+ severities, same file from the same seed | Done | `data/incidents.csv`, `evidence/dataset-hash.txt` |
| 2 | Held-out test, severity accuracy 0.80+, macro F1 for both, a baseline | Done | `metrics.json` |
| 3 | Deployment with memory limits, answers in under 500 ms | Done, slowest of 10 runs was 1.7 ms | `evidence/describe-deploy.txt`, `evidence/timing.txt` |
| 4 | NetworkPolicy only lets in what I documented, and a pod that isn't allowed gets blocked | Done | `evidence/netpol-blocked.txt` |
| 5 | Added pods under 512Mi of memory limits, image under 600 MB | Done, 256Mi and 578 MB | `evidence/memory.txt`, `evidence/image-size.txt` |

### Results

| On the held-out 1,200 rows | Baseline (most common label) | Model (TF-IDF + logistic regression) |
|---|---|---|
| Severity accuracy / macro F1 | 0.334 / 0.125 | 0.956 / 0.958 |
| Category accuracy / macro F1 | 0.207 / 0.069 | 0.905 / 0.905 |

Since I wrote the labeling rules, that score mostly shows the model learned my rules. On 20 titles I wrote with wording the generator never uses (`data/hard-test.csv`), it only got the category right on 13 of 20 (0.65) and the severity on 7 of 20 (0.35). One it gets wrong is "Forklift hydraulics leaking so it got pulled from service", it says Vehicles (right) but Low severity when it should be High, because it never saw words like "hydraulics" or "pulled from service". The confidence on that severity was low, which is why the answer shows it.

### Controls, risks and evidence

- [`CONTROL-MATRIX.md`](capstone/ml-ai/CONTROL-MATRIX.md) has 20 controls for the service and the stack under it. Each one is a rule with one yes/no test and a saved evidence file.
- [`RISK-REGISTER.md`](capstone/ml-ai/RISK-REGISTER.md) has 9 risks scored before and after remediation.
- [`collect-evidence.sh`](capstone/ml-ai/collect-evidence.sh) runs every test, saves the output to a new timestamped folder in `capstone/ml-ai/evidence/` along with an Environment Checkpoint, and rewrites the matrix. Run it with `./capstone/ml-ai/collect-evidence.sh`.

## How to run this

This brings everything back on a fresh Ubuntu in WSL2 using only this repo. Anything that goes wrong when I rebuild gets logged in [`REBUILD-GAPS.md`](capstone/ml-ai/REBUILD-GAPS.md).

1. **Install Ubuntu in WSL2.** In PowerShell: `wsl --install -d Ubuntu-26.04` and make the user `daned`.
2. **Turn on systemd** (k3s and Docker need it). In Ubuntu: `printf '[boot]\nsystemd=true\n' | sudo tee /etc/wsl.conf`, then in PowerShell `wsl --shutdown` and open it again with `wsl -d Ubuntu-26.04`.
3. **Get the repo** (Week 3 wiki Part 1):
   ```bash
   sudo apt update && sudo apt install -y git gh
   gh auth login
   git config --global user.name "Dane DeGiacomo"
   git config --global user.email degia005@umn.edu
   gh repo clone degia005/inet4031-degia005 ~/inet4031-degia005 && cd ~/inet4031-degia005
   ```
4. **Copy a database backup over** (Week 9 README). The PC's files are under `/mnt/c`: `mkdir -m 700 ~/backups && cp /mnt/c/<path to>/<backup>.dump ~/backups/`
5. **Run the rebuild script:** `bash capstone/ml-ai/rebuild/fresh-vm.sh`. It installs Docker, k3s, OpenTofu, Helm and k6 the way the Week 3 to 10 wikis do, makes `week-5/terraform.tfvars`, builds and imports both images, runs `./week-7/deploy.sh`, restores the backup, puts the cron lines back, makes `~/ml-ai-venv`, and ends with the proof of life (same dataset hash, models load, one request answers).
6. **Close Ubuntu and open it again** so the docker group and `KUBECONFIG` apply.

To recheck criteria 1 and 2 by hand, from `capstone/ml-ai/` (outputs go to `/tmp` so the deploy script doesn't see changed files):

```bash
~/ml-ai-venv/bin/python generate_data.py --seed 4031 --out /tmp/incidents.csv && sha256sum /tmp/incidents.csv data/incidents.csv
~/ml-ai-venv/bin/python train.py --data data/incidents.csv --models /tmp/models --metrics /tmp/metrics.json
```
