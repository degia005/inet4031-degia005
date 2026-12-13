#!/usr/bin/env bash
# Collect evidence for the ML & AI capstone controls.
#
# Every control is a rule with one yes/no test. The output of each test is saved
# to its own file in a new timestamped folder under evidence/, next to a summary,
# an Environment Checkpoint and the tool versions on this machine. Then
# CONTROL-MATRIX.md is rewritten from the results, so the matrix always matches
# the newest run.
#
# It only reads the repo, GitHub and the cluster. Nothing gets deployed or changed
# besides the new evidence folder and CONTROL-MATRIX.md.
#
# Usage, from anywhere in the repo: ./capstone/ml-ai/collect-evidence.sh

set -u

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export KUBECONFIG="${KUBECONFIG:-$HOME/.kube/config}"
export LC_ALL=C

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
T="capstone/ml-ai"
RUN="run-$(date -u +%Y%m%d-%H%M%S)"
OUT="$T/evidence/$RUN"
MATRIX="$T/CONTROL-MATRIX.md"
START="$(date +%s)"

cd "$REPO" || exit 1
mkdir -p "$OUT"

# Is the cluster answering? The repo checks still run if it isn't.
CLUSTER=no
if command -v kubectl >/dev/null 2>&1 && timeout 20 kubectl get nodes >/dev/null 2>&1; then
  CLUSTER=yes
fi

ROWS=""
pass=0
fail=0
accepted=0

# Print a command, then run it (60 seconds at most).
show() { echo "\$ $*"; timeout 60 "$@"; }

# check ID AREA CONTROL SOURCE TEST FUNCTION [RISK]
# Runs FUNCTION, saves its output to evidence/<run>/ID.txt and adds a row to the matrix.
# If RISK is given, a failing test is recorded as an accepted risk instead of a Fail.
check() {
  local id="$1" area="$2" control="$3" source="$4" test="$5" fn="$6" risk="${7:-}"
  local file="$OUT/$id.txt" status
  {
    echo "# $id: $control"
    echo "# Test: $test"
    echo "# Run: $(date -u '+%Y-%m-%d %H:%M:%S UTC') on $(hostname)"
    echo
  } > "$file"
  if "$fn" >> "$file" 2>&1; then
    status="Pass"; pass=$((pass + 1))
  elif [ -n "$risk" ]; then
    status="Accepted Risk ($risk)"; accepted=$((accepted + 1))
  else
    status="Fail"; fail=$((fail + 1))
  fi
  { echo; echo "RESULT: $status"; } >> "$file"
  printf '%-4s %-19s %s\n' "$id" "$status" "$control" | tee -a "$OUT/summary.txt"
  ROWS="${ROWS}| $id | $area | $control | $source | $test | $status | [$id.txt](evidence/$RUN/$id.txt) |
"
}

# ------------------------------------------------------------------ data and model

c01() {
  local tmp h1 h2 h3
  tmp="$(mktemp -d)"
  show python3 "$T/generate_data.py" --seed 4031 --out "$tmp/run1.csv" || return 1
  show python3 "$T/generate_data.py" --seed 4031 --out "$tmp/run2.csv" || return 1
  h1="$(sha256sum < "$tmp/run1.csv" | cut -d' ' -f1)"
  h2="$(sha256sum < "$tmp/run2.csv" | cut -d' ' -f1)"
  h3="$(sha256sum < "$T/data/incidents.csv" | cut -d' ' -f1)"
  rm -rf "$tmp"
  echo "run 1:     $h1"
  echo "run 2:     $h2"
  echo "committed: $h3"
  [ "$h1" = "$h2" ] && [ "$h1" = "$h3" ]
}

c02() {
  local f="$T/data/incidents.csv" header emails phones
  header="$(head -n 1 "$f" | tr -d '\r')"
  emails="$(grep -c '@' "$f" || true)"
  phones="$(grep -cE '[0-9]{3}[-. ][0-9]{3}[-. ][0-9]{4}' "$f" || true)"
  echo "columns: $header"
  echo "rows:    $(($(wc -l < "$f") - 1))"
  echo "rows with an email address: $emails"
  echo "rows with a phone number:   $phones"
  [ "$header" = "id,title,category,severity,created_at" ] && [ "$emails" = "0" ] && [ "$phones" = "0" ]
}

c03() {
  echo "\$ read $T/metrics.json and compare its dataset hash to $T/data/incidents.csv"
  python3 - "$T/metrics.json" "$T/data/incidents.csv" <<'PY'
import hashlib
import json
import sys

m = json.load(open(sys.argv[1]))
s = m["split"]
file_hash = hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest()
print("rows", m["dataset"]["rows"], "train", s["train"], "test", s["test"], "test_size", s["test_size"])
print("dataset hash in metrics.json:", m["dataset"]["sha256"])
print("dataset hash of the file:    ", file_hash)
ok = s["train"] + s["test"] == m["dataset"]["rows"] and s["test"] > 0
ok = ok and m["dataset"]["sha256"] == file_hash
for target in ("category", "severity"):
    b, model = m["baseline"][target], m["model"][target]
    print(f"{target}: baseline accuracy {b['accuracy']} macro F1 {b['macro_f1']},"
          f" model accuracy {model['accuracy']} macro F1 {model['macro_f1']}")
sys.exit(0 if ok else 1)
PY
}

c04() {
  echo "\$ read the severity numbers in $T/metrics.json"
  python3 - "$T/metrics.json" <<'PY'
import json
import sys

m = json.load(open(sys.argv[1]))
model, base = m["model"]["severity"]["accuracy"], m["baseline"]["severity"]["accuracy"]
print("severity accuracy:", model)
print("target:           ", 0.80)
print("baseline:         ", base, "(always says", m["baseline"]["severity"]["always_predicts"] + ")")
sys.exit(0 if model >= 0.80 and model > base else 1)
PY
}

c05() {
  local rc=0 bad keys big f
  for f in "$T/requirements.txt" "$T/service/requirements.txt"; do
    [ -f "$f" ] || continue
    echo "\$ look for hosted AI or deep learning packages in $f"
    bad="$(grep -inE '^(openai|anthropic|google-generativeai|cohere|mistralai|boto3|torch|tensorflow|transformers|huggingface-hub)([=<>~ ]|$)' "$f" || true)"
    echo "${bad:-none found}"
    [ -z "$bad" ] || rc=1
  done
  echo
  echo "\$ git grep for key patterns (AWS keys, sk- keys, GitHub tokens, private keys) in tracked files"
  keys="$(git grep -nIE 'AKIA[0-9A-Z]{16}|sk-[A-Za-z0-9]{32,}|gh[pousr]_[A-Za-z0-9]{36}|-----BEGIN [A-Z ]*PRIVATE KEY-----' -- . || true)"
  echo "${keys:-none found}"
  [ -z "$keys" ] || rc=1
  echo
  show ls -l "$T/models"
  big="$(find "$T/models" -type f -size +5M)"
  echo "model files over 5 MB: ${big:-none}"
  [ -z "$big" ] || rc=1
  return "$rc"
}

c06() {
  local f="$T/requirements.txt" unpinned
  unpinned="$(grep -vE '^[[:space:]]*(#|$)' "$f" | grep -vE '^[A-Za-z0-9._-]+==[A-Za-z0-9.]+$' || true)"
  echo "packages in $f: $(grep -cvE '^[[:space:]]*(#|$)' "$f")"
  echo "lines without an exact == version: ${unpinned:-none}"
  [ -z "$unpinned" ]
}

# ------------------------------------------------------------------ repo and pipeline

SECRET_FILES='\.tfvars$|\.tfstate|(^|/)\.env$'

c07() {
  local rc=0 p tracked
  for p in 'week-5/terraform.tfvars' 'week-5/*.tfstate' 'week-4/.env'; do
    if grep -qxF "$p" .gitignore; then echo ".gitignore has $p"; else echo ".gitignore is MISSING $p"; rc=1; fi
  done
  echo
  echo "\$ git ls-files, looking for tfvars, tfstate and .env files"
  tracked="$(git ls-files | grep -E "$SECRET_FILES" || true)"
  echo "${tracked:-none tracked}"
  [ -z "$tracked" ] || rc=1
  return "$rc"
}

c08() {
  local ever
  echo "\$ git log --all --diff-filter=A --name-only, looking for tfvars, tfstate and .env files"
  ever="$(git log --all --diff-filter=A --name-only --format= | grep -E "$SECRET_FILES" | sort -u || true)"
  echo "${ever:-none ever committed}"
  echo "commits checked: $(git rev-list --all --count)"
  [ -z "$ever" ]
}

c09() {
  local slug out id
  slug="$(git remote get-url origin | sed -E 's#^(git@github\.com:|https://github\.com/)##; s#\.git$##')"
  echo "\$ gh api repos/$slug/rulesets"
  if ! out="$(gh api "repos/$slug/rulesets" --jq '.[] | "\(.name) \(.enforcement) \(.id)"' 2>&1)"; then
    echo "$out"
    echo "(gh couldn't read the rulesets. Is gh installed and logged in?)"
    return 1
  fi
  echo "${out:-no rulesets}"
  id="$(printf '%s\n' "$out" | awk '$1 == "protect-master" && $2 == "active" { print $3 }')"
  [ -n "$id" ] || return 1
  echo
  echo "\$ gh api repos/$slug/rulesets/$id   (rule types and the required checks)"
  gh api "repos/$slug/rulesets/$id" --jq '.rules[] | .type, (.parameters.required_status_checks // [] | .[] | "  required check: " + .context)'
}

c10() {
  local f=.github/workflows/deploy-gate.yml
  show grep -nE 'pull_request|name: security scan|POLICY:|checkov ' "$f"
  grep -q 'pull_request' "$f" && grep -q 'checkov' "$f" && grep -q 'CKV_K8S_' "$f"
}

c11() {
  local f=week-7/deploy.sh
  show grep -nE 'completed success|BLOCKED|will be destroyed' "$f"
  grep -q '"completed success"' "$f" && grep -q 'will be destroyed|must be replaced' "$f"
}

# ------------------------------------------------------------------ workload and network

c12() {
  local rc=0 f
  for f in week-5/web.tf week-5/exporter.tf; do
    show grep -nE 'run_as_non_root|run_as_user' "$f"
    grep -q 'run_as_non_root = true' "$f" || rc=1
  done
  if [ "$CLUSTER" = yes ]; then
    echo
    show kubectl exec deploy/web -- id || echo "(the web pod isn't answering right now)"
  fi
  return "$rc"
}

c13() {
  local rc=0 f
  for f in week-5/web.tf week-5/exporter.tf; do
    show grep -nE 'allow_privilege_escalation|drop +=' "$f"
    grep -q 'allow_privilege_escalation = false' "$f" && grep -q 'drop = \["ALL"\]' "$f" || rc=1
  done
  return "$rc"
}

c14() {
  local rc=0 f
  for f in week-5/*.tf; do
    grep -q 'kubernetes_deployment_v1' "$f" || continue
    show grep -nE 'requests = \{|limits = \{|cpu +=|memory +=' "$f"
    if [ "$(grep -c 'requests = {' "$f")" -lt 1 ] || [ "$(grep -c 'limits = {' "$f")" -lt 1 ] ||
       [ "$(grep -cE 'cpu +=' "$f")" -lt 2 ] || [ "$(grep -cE 'memory +=' "$f")" -lt 2 ]; then
      echo "MISSING a request or a limit in $f"; rc=1
    fi
    echo
  done
  return "$rc"
}

c15() {
  local f=week-5/network.tf
  show grep -nE 'name +=|match_labels|policy_types|port +=|protocol' "$f"
  if [ "$CLUSTER" = yes ]; then
    echo
    show kubectl get networkpolicy db-clients || echo "(db-clients isn't in the cluster right now)"
  fi
  grep -q 'name = "db-clients"' "$f" && grep -q 'match_labels = { app = "db" }' "$f" &&
    grep -q 'match_labels = { app = "web" }' "$f" && grep -q 'policy_types = \["Ingress"\]' "$f"
}

# ------------------------------------------------------------------ inference service

NOT_YET="doesn't exist yet, the inference service hasn't been added to this branch"

c16() {
  local f=week-5/ml-infer.tf total
  [ -f "$f" ] || { echo "$f $NOT_YET"; return 1; }
  show grep -nE 'requests = \{|limits = \{|memory +=' "$f"
  total="$(awk '/limits = \{/ { inside = 1 } inside && /memory/ { gsub(/[^0-9]/, ""); sum += $0; inside = 0 } END { print sum + 0 }' "$f")"
  echo
  echo "memory limits added by $f: ${total}Mi of the 512Mi budget"
  [ -f "$T/evidence/memory.txt" ] && { echo; echo "== $T/evidence/memory.txt"; cat "$T/evidence/memory.txt"; }
  [ "$total" -gt 0 ] && [ "$total" -le 512 ]
}

c17() {
  local f=week-5/ml-infer.tf e="$T/evidence/netpol-blocked.txt"
  [ -f "$f" ] || { echo "$f $NOT_YET"; return 1; }
  show grep -nE 'kubernetes_network_policy_v1|ml-infer-clients|match_labels|policy_types|port +=' "$f"
  grep -q 'kubernetes_network_policy_v1' "$f" && grep -q 'match_labels = { app = "web" }' "$f" || return 1
  [ -f "$e" ] || { echo; echo "$e doesn't exist yet, so the blocked-pod test hasn't been saved"; return 1; }
  echo
  echo "== $e"
  cat "$e"
}

c18() {
  local d="$T/service/Dockerfile" e="$T/evidence/image-size.txt"
  [ -f "$d" ] || { echo "$d $NOT_YET"; return 1; }
  show grep -nE '^FROM|^USER' "$d"
  grep -qE '^USER +[1-9]' "$d" || { echo "the Dockerfile doesn't switch to a non-root user"; return 1; }
  [ -f "$e" ] || { echo; echo "$e doesn't exist yet, so the image size hasn't been saved"; return 1; }
  echo
  echo "== $e"
  cat "$e"
}

c19() {
  local f="$T/service/app.py"
  [ -f "$f" ] || { echo "$f $NOT_YET"; return 1; }
  show grep -n 'advisory' "$f"
}

c20() {
  local f=week-5/db.tf
  echo "\$ grep -n run_as_non_root $f"
  grep -n 'run_as_non_root' "$f" || echo "(not set. The postgres:16 container starts as root and its entrypoint switches to the postgres user)"
  grep -q 'run_as_non_root = true' "$f"
}

# ------------------------------------------------------------------ environment files

checkpoint() {
  local ip
  echo "# Environment Checkpoint, $(date -u '+%Y-%m-%d %H:%M UTC'), $(hostname)"
  echo
  if [ "$CLUSTER" = yes ]; then
    show kubectl get nodes; echo
    show kubectl get pods -A; echo
    show kubectl get networkpolicy; echo
    ip="$(kubectl get service web -o jsonpath='{.spec.clusterIP}' 2>/dev/null)"
    echo "\$ curl -s http://${ip:-<no web service>}:8080/health"
    [ -n "$ip" ] && curl -s -m 5 "http://$ip:8080/health"
    echo; echo
    echo "\$ ./week-10/sql.sh"
    timeout 30 ./week-10/sql.sh; echo
  else
    echo "kubectl can't reach the cluster on this machine right now, so the cluster commands were skipped."
    echo
  fi
  echo "\$ tail -5 ~/deploy.log"
  tail -5 "$HOME/deploy.log" 2>/dev/null || echo "(no deploy log on this machine yet)"
  echo
  show free -h
}

# Print the first line of a tool's version, or say it isn't installed.
ver() {
  if command -v "$1" >/dev/null 2>&1; then "$@" 2>&1 | head -n 1; else echo "not installed"; fi
}

tool_versions() {
  local py="$HOME/ml-ai-venv/bin/python"
  echo "# Tool versions on $(hostname), $(date -u '+%Y-%m-%d %H:%M UTC')"
  echo
  # shellcheck disable=SC1091
  echo "OS: $(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME")"
  echo "python3: $(ver python3 --version)"
  echo "git: $(ver git --version)"
  echo "docker: $(ver docker --version)"
  echo "kubectl: $(ver kubectl version --client)"
  echo "tofu: $(ver tofu version)"
  echo "helm: $(ver helm version --short)"
  echo "gh: $(ver gh --version)"
  echo "jq: $(ver jq --version)"
  echo "curl: $(ver curl --version | cut -d' ' -f1-2)"
  if [ -x "$py" ]; then
    echo "ml-ai-venv: $("$py" -c 'import sys, sklearn, numpy, scipy, joblib; from importlib.metadata import version; print("Python", sys.version.split()[0], "scikit-learn", sklearn.__version__, "numpy", numpy.__version__, "scipy", scipy.__version__, "joblib", joblib.__version__, "flask", version("flask"))' 2>&1)"
  else
    echo "ml-ai-venv: not set up on this machine"
  fi
}

# ------------------------------------------------------------------ run everything

{
  echo "# Evidence run $RUN"
  echo "# $(date -u '+%Y-%m-%d %H:%M UTC') on $(hostname), commit $(git rev-parse --short HEAD) on $(git rev-parse --abbrev-ref HEAD)"
  echo "# cluster reachable: $CLUSTER"
  echo
} | tee "$OUT/summary.txt"

check C01 "Data" "Training data is synthetic and only comes from my generator with a fixed seed" \
  "Elena: synthetic data only. Criterion 1" \
  "Run the generator twice with seed 4031 and compare both hashes to the committed file" c01
check C02 "Data" "The dataset only has the five columns the model needs and no contact details" \
  "Elena: no real employee or customer data" \
  "Check the header and scan every row for email addresses and phone numbers" c02
check C03 "Model" "The model is scored on a held-out test set, next to a baseline" \
  "Criterion 2" \
  "Read metrics.json: train and test add up to every row, the dataset hash matches the file, baseline and model are both there" c03
check C04 "Model" "Severity accuracy is at least 0.80 and beats the baseline" \
  "Criterion 2" \
  "Read the severity numbers in metrics.json" c04
check C05 "Model" "No paid APIs, no API keys, no downloaded models" \
  "Marcus: no paid services, no API keys, no large model downloads" \
  "Look for hosted AI packages in requirements.txt, scan tracked files for key patterns, check both model files are under 5 MB" c05
check C06 "Model" "Python packages are pinned to exact versions" \
  "Track README: a saved model only loads reliably on the scikit-learn version that trained it" \
  "Every line in requirements.txt uses ==" c06
check C07 "Repo" "Secret files are ignored by git and not tracked" \
  "Weeks 5 and 8: tfvars, state and .env files hold passwords" \
  "Check .gitignore and git ls-files" c07
check C08 "Repo" "No secret file was ever committed" \
  "Same as C07, for the whole history" \
  "Search every commit for a tfvars, tfstate or .env file being added" c08
check C09 "Pipeline" "master only changes through a pull request that passes the required checks" \
  "Week 8 ruleset protect-master" \
  "Ask GitHub for the repo's rulesets" c09
check C10 "Pipeline" "A security scan runs on every pull request" \
  "Week 8 shift left. Track rule: the gate checks your additions" \
  "Check the Deploy gate workflow for the Checkov scan and its rules" c10
check C11 "Pipeline" "The deploy waits for the gate and stops if a plan would delete or replace anything" \
  "Weeks 7 and 8" \
  "Check week-7/deploy.sh for both guards" c11
check C12 "Workload" "web and db-exporter run as a non-root user" \
  "Week 8 hardening" \
  "Check the OpenTofu files, and the live web pod when the cluster is up" c12
check C13 "Workload" "web and db-exporter can't escalate privileges and drop every capability" \
  "Week 8 hardening" \
  "Check the OpenTofu files" c13
check C14 "Workload" "Every Deployment has CPU and memory requests and limits" \
  "One shared server. Gate rules" \
  "Check every Deployment file in week-5" c14
check C15 "Network" "Only web and db-exporter can connect to the database" \
  "Weeks 8 and 9, NetworkPolicy db-clients" \
  "Check week-5/network.tf, and the live policy when the cluster is up" c15
check C16 "Inference service" "ml-infer has memory requests and limits, and my additions stay under 512Mi" \
  "Criteria 3 and 5" \
  "Add up the memory limits in week-5/ml-infer.tf" c16
check C17 "Inference service" "Only web pods can reach ml-infer, any other pod is blocked" \
  "Criterion 4" \
  "Check the NetworkPolicy in week-5/ml-infer.tf and the saved blocked-pod test" c17
check C18 "Inference service" "The inference image runs as a non-root user and is under 600 MB" \
  "Criterion 5 and Week 8 hardening" \
  "Check the Dockerfile and the saved docker image ls output" c18
check C19 "Inference service" "Every suggestion is marked advisory, a person makes the call" \
  "Elena: suggestions are advice, never an automatic action" \
  "Check the service code for the advisory field" c19
check C20 "Workload" "The database container runs as a non-root user" \
  "Week 8 known limitation" \
  "Check week-5/db.tf" c20 R8

checkpoint > "$OUT/environment-checkpoint.txt" 2>&1
tool_versions > "$OUT/tool-versions.txt" 2>&1

TOTAL=$((pass + fail + accepted))
TOOK=$(($(date +%s) - START))
{
  echo
  echo "Pass $pass, Fail $fail, Accepted Risk $accepted, out of $TOTAL controls. Took $TOOK seconds."
} | tee -a "$OUT/summary.txt"

{
  echo "# Control Matrix: ML & AI track"
  echo
  echo "Each row is a rule, one yes/no test for it, and the saved output of that test. \`collect-evidence.sh\` runs every test and rewrites this file, so the statuses always come from the newest run. Don't edit it by hand."
  echo
  echo "Newest run: \`evidence/$RUN/\` ($(date -u '+%Y-%m-%d %H:%M UTC'), commit $(git rev-parse --short HEAD)). Pass $pass, Fail $fail, Accepted Risk $accepted, out of $TOTAL."
  echo
  echo "| ID | Area | Control | Where it comes from | Test | Status | Evidence |"
  echo "|---|---|---|---|---|---|---|"
  printf '%s' "$ROWS"
  echo
  echo "The same folder also has \`summary.txt\`, \`environment-checkpoint.txt\` and \`tool-versions.txt\`. The risks these controls are for are in [RISK-REGISTER.md](RISK-REGISTER.md)."
} > "$MATRIX"

echo
echo "Evidence saved to $OUT"
echo "Matrix rewritten: $MATRIX"
