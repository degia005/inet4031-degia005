# Risk Register: ML & AI track

These are the risks I see in putting a severity and category suggestion service next to `statustracker`. Each one is scored before I did anything about it and again after, so you can see what the controls actually change.

Likelihood and impact both go from 1 to 5, and the score is likelihood times impact. I'm calling 15 and up High, 8 to 14 Medium, and under 8 Low. Owners are from the Harborlight cast, since they're the ones who would have to live with the risk.

## Before remediation

This is where things stood at kickoff, with nothing added for the new service yet.

| ID | Risk | Owner | Likelihood | Impact | Score |
|---|---|---|---|---|---|
| R1 | Agents trust a wrong severity suggestion and a serious incident sits unread | Priya Nair | 4 | 4 | 16 High |
| R2 | Real customer or employee data ends up in the training data | Elena Brandt | 2 | 5 | 10 Medium |
| R3 | The model mostly learned my own labeling rules, so it does worse on real incident wording and gets worse as wording changes | Priya Nair | 4 | 3 | 12 Medium |
| R4 | Any pod in the cluster can call the inference service, because my VM has no default-deny | Sam Whitfield | 4 | 3 | 12 Medium |
| R5 | The new pod uses too much memory on the one shared server and takes web or db down with it | Marcus Reyes | 3 | 4 | 12 Medium |
| R6 | A password, state file or API key gets committed to the repo | Sam Whitfield | 2 | 5 | 10 Medium |
| R7 | A bad change reaches the cluster, like an unreviewed push or a plan that deletes the database volume | Sam Whitfield | 3 | 5 | 15 High |
| R8 | A container running as root makes a break-in a lot worse | Sam Whitfield | 3 | 4 | 12 Medium |
| R9 | The environment is lost or won't start, so the service can't run or be shown | Dana Okafor | 4 | 4 | 16 High |

Before: 3 High, 6 Medium, 0 Low. Scores add up to 115.

## After remediation

A risk only counts as remediated once its controls show Pass in [CONTROL-MATRIX.md](CONTROL-MATRIX.md). Until then the after score is the target, and the Status column says what's still open.

| ID | What I did about it | Controls | Likelihood | Impact | Score | Treatment | Status |
|---|---|---|---|---|---|---|---|
| R1 | Every answer comes with a confidence and is marked advisory, the model is scored next to a baseline, and one wrong prediction is written up so nobody thinks it's always right | C03, C04, C19 | 3 | 3 | 9 Medium | Reduce | Done. The wrong prediction is in `evidence/wrong-prediction.txt` |
| R2 | All data comes from my generator with a fixed seed, the hash is checked on every evidence run, and the file is scanned for contact details | C01, C02 | 1 | 5 | 5 Low | Reduce | Done |
| R3 | The generator adds mixed titles and noisy labels on purpose, the baseline sits next to the model, and a harder test set with wording it never saw shows where not to trust it. The data can be rebuilt and the model retrained from the seed | C03, C04 | 4 | 2 | 8 Medium | Accept, and keep the impact down | Accepted. The harder test set is `data/hard-test.csv`, results in `evidence/hard-test-results.txt` |
| R4 | A NetworkPolicy that only lets `app: web` reach ml-infer, plus a saved test of another pod getting blocked | C17 | 1 | 3 | 3 Low | Reduce | Done. The blocked-pod test is in `evidence/netpol-blocked.txt` |
| R5 | ml-infer gets a 128Mi request and a 256Mi limit, my additions stay under 512Mi, and the gate fails any container without limits | C10, C14, C16 | 2 | 2 | 4 Low | Reduce | Done |
| R6 | Secret files are in `.gitignore` and were never committed, the service doesn't need any keys, and the evidence script scans tracked files for key patterns | C05, C07, C08 | 1 | 5 | 5 Low | Reduce | Done |
| R7 | master only changes through a pull request that passes the gate, and the deploy script waits for the gate and stops if a plan would delete or replace anything | C09, C10, C11 | 1 | 5 | 5 Low | Reduce | Done |
| R8 | web and db-exporter run as non-root with no privilege escalation, and so does ml-infer. db still starts as root because of the postgres image | C12, C13, C18, C20 | 2 | 4 | 8 Medium | Reduce, and accept the db part for now | Done for web, db-exporter and ml-infer. The db part is accepted |
| R9 | Everything is in git, each week's README has its rebuild steps, the database has a backup and a restore script, and the evidence script runs on a fresh clone | C01, C06, and the Environment Checkpoint in every evidence run | 2 | 3 | 6 Low | Reduce | Done. Rebuilt on WSL2, see [REBUILD-GAPS.md](REBUILD-GAPS.md) |

After: 0 High, 3 Medium, 6 Low. Scores add up to 53.

As of evidence run `run-20261213-170115`, every control these risks lean on passes, except C20, which is the accepted part of R8.

## Notes

- R9 is the one that actually happened to me. My original VirtualBox VM got starved of CPU and the db pod wouldn't start, so I had to move the whole thing to a different setup. That's why it starts as High.
- R8 is the accepted one. Running Postgres as non-root means changing the image setup and the volume permissions, and I didn't want to risk the database for it this sprint. Only web and db-exporter can reach db (C15), which is what keeps that risk Medium.
- R3 can't really go away with synthetic data. The honest answer is to say so, measure it with the harder test set, and keep a person making the final call.
