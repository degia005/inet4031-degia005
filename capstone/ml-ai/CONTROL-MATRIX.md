# Control Matrix: ML & AI track

Each row is a rule, one yes/no test for it, and the saved output of that test. `collect-evidence.sh` runs every test and rewrites this file, so the statuses always come from the newest run. Don't edit it by hand.

Newest run: `evidence/run-20261213-170115/` (2026-12-13 17:01 UTC, commit 694cc31). Pass 19, Fail 0, Accepted Risk 1, out of 20.

| ID | Area | Control | Where it comes from | Test | Status | Evidence |
|---|---|---|---|---|---|---|
| C01 | Data | Training data is synthetic and only comes from my generator with a fixed seed | Elena: synthetic data only. Criterion 1 | Run the generator twice with seed 4031 and compare both hashes to the committed file | Pass | [C01.txt](evidence/run-20261213-170115/C01.txt) |
| C02 | Data | The dataset only has the five columns the model needs and no contact details | Elena: no real employee or customer data | Check the header and scan every row for email addresses and phone numbers | Pass | [C02.txt](evidence/run-20261213-170115/C02.txt) |
| C03 | Model | The model is scored on a held-out test set, next to a baseline | Criterion 2 | Read metrics.json: train and test add up to every row, the dataset hash matches the file, baseline and model are both there | Pass | [C03.txt](evidence/run-20261213-170115/C03.txt) |
| C04 | Model | Severity accuracy is at least 0.80 and beats the baseline | Criterion 2 | Read the severity numbers in metrics.json | Pass | [C04.txt](evidence/run-20261213-170115/C04.txt) |
| C05 | Model | No paid APIs, no API keys, no downloaded models | Marcus: no paid services, no API keys, no large model downloads | Look for hosted AI packages in requirements.txt, scan tracked files for key patterns, check both model files are under 5 MB | Pass | [C05.txt](evidence/run-20261213-170115/C05.txt) |
| C06 | Model | Python packages are pinned to exact versions | Track README: a saved model only loads reliably on the scikit-learn version that trained it | Every line in requirements.txt uses == | Pass | [C06.txt](evidence/run-20261213-170115/C06.txt) |
| C07 | Repo | Secret files are ignored by git and not tracked | Weeks 5 and 8: tfvars, state and .env files hold passwords | Check .gitignore and git ls-files | Pass | [C07.txt](evidence/run-20261213-170115/C07.txt) |
| C08 | Repo | No secret file was ever committed | Same as C07, for the whole history | Search every commit for a tfvars, tfstate or .env file being added | Pass | [C08.txt](evidence/run-20261213-170115/C08.txt) |
| C09 | Pipeline | master only changes through a pull request that passes the required checks | Week 8 ruleset protect-master | Ask GitHub for the repo's rulesets | Pass | [C09.txt](evidence/run-20261213-170115/C09.txt) |
| C10 | Pipeline | A security scan runs on every pull request | Week 8 shift left. Track rule: the gate checks your additions | Check the Deploy gate workflow for the Checkov scan and its rules | Pass | [C10.txt](evidence/run-20261213-170115/C10.txt) |
| C11 | Pipeline | The deploy waits for the gate and stops if a plan would delete or replace anything | Weeks 7 and 8 | Check week-7/deploy.sh for both guards | Pass | [C11.txt](evidence/run-20261213-170115/C11.txt) |
| C12 | Workload | web and db-exporter run as a non-root user | Week 8 hardening | Check the OpenTofu files, and the live web pod when the cluster is up | Pass | [C12.txt](evidence/run-20261213-170115/C12.txt) |
| C13 | Workload | web and db-exporter can't escalate privileges and drop every capability | Week 8 hardening | Check the OpenTofu files | Pass | [C13.txt](evidence/run-20261213-170115/C13.txt) |
| C14 | Workload | Every Deployment has CPU and memory requests and limits | One shared server. Gate rules | Check every Deployment file in week-5 | Pass | [C14.txt](evidence/run-20261213-170115/C14.txt) |
| C15 | Network | Only web and db-exporter can connect to the database | Weeks 8 and 9, NetworkPolicy db-clients | Check week-5/network.tf, and the live policy when the cluster is up | Pass | [C15.txt](evidence/run-20261213-170115/C15.txt) |
| C16 | Inference service | ml-infer has memory requests and limits, and my additions stay under 512Mi | Criteria 3 and 5 | Add up the memory limits in week-5/ml-infer.tf | Pass | [C16.txt](evidence/run-20261213-170115/C16.txt) |
| C17 | Inference service | Only web pods can reach ml-infer, any other pod is blocked | Criterion 4 | Check the NetworkPolicy in week-5/ml-infer.tf and the saved blocked-pod test | Pass | [C17.txt](evidence/run-20261213-170115/C17.txt) |
| C18 | Inference service | The inference image runs as a non-root user and is under 600 MB | Criterion 5 and Week 8 hardening | Check the Dockerfile and the saved docker image ls output | Pass | [C18.txt](evidence/run-20261213-170115/C18.txt) |
| C19 | Inference service | Every suggestion is marked advisory, a person makes the call | Elena: suggestions are advice, never an automatic action | Check the service code for the advisory field | Pass | [C19.txt](evidence/run-20261213-170115/C19.txt) |
| C20 | Workload | The database container runs as a non-root user | Week 8 known limitation | Check week-5/db.tf | Accepted Risk (R8) | [C20.txt](evidence/run-20261213-170115/C20.txt) |

The same folder also has `summary.txt`, `environment-checkpoint.txt` and `tool-versions.txt`. The risks these controls are for are in [RISK-REGISTER.md](RISK-REGISTER.md).
