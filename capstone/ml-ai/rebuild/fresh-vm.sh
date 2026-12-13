#!/usr/bin/env bash
# fresh-vm.sh - bring the whole stack and the ML & AI capstone back on a fresh Ubuntu (WSL2 or a VM).
# Run it from the repo root after cloning (README, "How to run this", step 5):
#   bash capstone/ml-ai/rebuild/fresh-vm.sh
# Each step says which lab wiki or README it comes from. It's safe to run again,
# and everything it prints also goes to ~/rebuild.log.

set -u
export PATH="/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

REPO="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "Run this from inside the cloned repo."; exit 1; }
cd "$REPO" || exit 1
LOG="$HOME/rebuild.log"
PF_PID=""
exec > >(tee -a "$LOG") 2>&1

step() { printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; }
ok()   { printf '\033[32mok\033[0m %s\n' "$*"; }
warn() { printf '\033[33mnote:\033[0m %s\n' "$*"; }
die()  { printf '\n\033[1;31mSTOPPED:\033[0m %s\n' "$*"; echo "Write this in capstone/ml-ai/REBUILD-GAPS.md, fix it, then run the script again."; exit 1; }
cleanup() { [ -n "$PF_PID" ] && kill "$PF_PID" 2>/dev/null; true; }
trap cleanup EXIT

echo "Rebuild started $(date -u '+%Y-%m-%d %H:%M UTC') on $(hostname), repo at $(git rev-parse --short HEAD)"
sudo -v || die "this needs sudo for package installs and k3s"

# ---------------------------------------------------------------- 1
step "1. Base packages (Week 1 wiki Part 6, track README Tools Available)"
sudo apt-get update -qq && sudo apt-get install -y -qq git curl jq ca-certificates cron openssl python3 python3-venv >/dev/null \
  || die "apt-get install failed"
ok "git, curl, jq, cron, python3-venv installed"

# ---------------------------------------------------------------- 2
step "2. Docker Engine from Docker's repository (Week 3 wiki Part 4)"
if ! command -v docker >/dev/null 2>&1; then
  for pkg in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do sudo apt-get remove -y -qq "$pkg" >/dev/null 2>&1; done
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc || die "couldn't download Docker's key"
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
    | sudo tee /etc/apt/sources.list.d/docker.list >/dev/null
  sudo apt-get update -qq
  sudo apt-get install -y -qq docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin >/dev/null || die "Docker install failed"
  sudo usermod -aG docker "$USER"
fi
DOCKER="docker"
docker info >/dev/null 2>&1 || DOCKER="sudo docker"   # the docker group only applies after logging in again
ok "$(docker --version)"

# ---------------------------------------------------------------- 3
step "3. k3s and kubeconfig (Week 4 wiki Part 8 Step 1)"
if grep -qi microsoft /proc/version; then
  # On WSL, / isn't a shared mount, and the Prometheus node exporter pod can't start without one,
  # so the first deploy times out. This fixes it now and on every WSL start (REBUILD-GAPS.md).
  sudo mount --make-rshared /
  grep -qs 'make-rshared' /etc/wsl.conf || sudo sed -i '/^\[boot\]/a command = mount --make-rshared /' /etc/wsl.conf
fi
MYIP=""
if [ "$(wslinfo --networking-mode 2>/dev/null)" = "consomme" ]; then
  # WSL's fallback network mode. 127.0.0.1 doesn't reach k3s there, so k3s can't reach itself and
  # never finishes starting. Listening on this machine's own IPv4 address fixes it (REBUILD-GAPS.md, gap 2).
  MYIP="$(ip -4 route get 1.1.1.1 | awk '{ for (i = 1; i <= NF; i++) if ($i == "src") print $(i + 1) }')"
  sudo mkdir -p /etc/rancher/k3s
  sudo grep -qs '^bind-address' /etc/rancher/k3s/config.yaml || echo "bind-address: $MYIP" | sudo tee -a /etc/rancher/k3s/config.yaml >/dev/null
fi
command -v k3s >/dev/null 2>&1 || { curl -sfL https://get.k3s.io | sh - || die "k3s install failed"; }
mkdir -p "$HOME/.kube"
for _ in $(seq 1 30); do sudo test -f /etc/rancher/k3s/k3s.yaml && break; sleep 2; done
sudo k3s kubectl config view --raw | tee "$HOME/.kube/config" >/dev/null
[ -n "$MYIP" ] && sed -i -E "s#server: https://[^:]+:6443#server: https://$MYIP:6443#" "$HOME/.kube/config"
chmod 600 "$HOME/.kube/config"
sudo chown "$USER" "$HOME/.kube/config"
grep -q 'export KUBECONFIG=$HOME/.kube/config' "$HOME/.bashrc" || echo 'export KUBECONFIG=$HOME/.kube/config' >> "$HOME/.bashrc"
export KUBECONFIG="$HOME/.kube/config"
kubectl wait --for=condition=Ready node --all --timeout=180s >/dev/null || die "the k3s node didn't become Ready"
ok "$(kubectl get nodes --no-headers)"

# ---------------------------------------------------------------- 4
step "4. OpenTofu (Week 5 wiki Part 2)"
if ! command -v tofu >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -fsSL https://get.opentofu.org/install-opentofu.sh -o /tmp/install-opentofu.sh || die "couldn't download the OpenTofu installer"
  chmod +x /tmp/install-opentofu.sh
  sudo /tmp/install-opentofu.sh --install-method deb || die "OpenTofu install failed"
  rm -f /tmp/install-opentofu.sh
fi
ok "$(tofu version | head -1)"

# ---------------------------------------------------------------- 5
step "5. Helm (Week 6 wiki Part 5 Step 1)"
if ! command -v helm >/dev/null 2>&1; then
  curl -fsSL -o /tmp/get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4 || die "couldn't download the Helm installer"
  chmod 700 /tmp/get_helm.sh && /tmp/get_helm.sh || die "Helm install failed"
  rm -f /tmp/get_helm.sh
fi
ok "helm $(helm version --short)"

# ---------------------------------------------------------------- 6
step "6. k6, pinned and checksummed (Week 10 wiki Step 1)"
if ! command -v k6 >/dev/null 2>&1; then
  K6_VERSION=2.3.0
  ARCH="$(dpkg --print-architecture)"
  case "$ARCH" in
    amd64) K6_SHA=39c3117b6af817592dcd0ce4242105c0a7af10948c2a425306f0be8f7a8a8ab1 ;;
    arm64) K6_SHA=5ca3433e8201da72a284aaa241a1bb5fb47f4abb4e384d39410ddd8062f49b90 ;;
    *) die "unsupported CPU type: $ARCH" ;;
  esac
  curl -fsSL -o /tmp/k6.tgz "https://github.com/grafana/k6/releases/download/v${K6_VERSION}/k6-v${K6_VERSION}-linux-${ARCH}.tar.gz" || die "couldn't download k6"
  echo "${K6_SHA}  /tmp/k6.tgz" | sha256sum -c - || die "the k6 checksum didn't match, don't go on"
  tar -xzf /tmp/k6.tgz -C /tmp
  sudo install -m 0755 "/tmp/k6-v${K6_VERSION}-linux-${ARCH}/k6" /usr/local/bin/k6
  rm -rf /tmp/k6.tgz "/tmp/k6-v${K6_VERSION}-linux-${ARCH}"
fi
ok "$(k6 version | head -1)"

# ---------------------------------------------------------------- 7
step "7. GitHub CLI is logged in (Week 3 wiki Part 1, needed by week-7/deploy.sh)"
gh auth status >/dev/null 2>&1 || die "gh isn't logged in. Run gh auth login (README step 3)"
ok "gh is logged in as $(gh api user -q .login)"
gh api "repos/{owner}/{repo}/rulesets" --jq '.[].name' 2>/dev/null | grep -qx protect-master \
  && ok "the protect-master ruleset is still on GitHub (Week 8 README)" \
  || warn "protect-master is missing. Recreate it: gh api --method POST repos/{owner}/{repo}/rulesets --input week-8/ruleset.json"

# ---------------------------------------------------------------- 8
step "8. OpenTofu variables (Week 5 README Requirements, Week 7 README rebuild step 2)"
if [ ! -f week-5/terraform.tfvars ]; then
  # A fresh install gets new secrets. They live only on this machine, and git ignores the file.
  ( umask 077
    cat > week-5/terraform.tfvars <<EOF
postgres_user     = "tracker"
postgres_password = "$(openssl rand -hex 16)"
postgres_db       = "statustracker"
flask_secret_key  = "$(openssl rand -hex 16)"
EOF
  )
  ok "made week-5/terraform.tfvars with new random secrets (mode 600)"
else
  ok "week-5/terraform.tfvars already there"
fi

# ---------------------------------------------------------------- 9
step "9. Build both images and import them into k3s (Week 4 wiki 'Get your web image into containerd', Week 10 README, track README Local VM notes)"
[ -f week-4/.env ] || { cp week-4/.env.example week-4/.env; chmod 600 week-4/.env; warn "copied week-4/.env.example to week-4/.env so Compose can build (git ignores it)"; }
if ! sudo k3s crictl images 2>/dev/null | grep -q 'week-4-web.*v2'; then
  $DOCKER compose -f week-4/docker-compose.yml build web || die "the web image build failed"
  $DOCKER tag week-4-web:latest week-4-web:v2
  $DOCKER save week-4-web:v2 -o /tmp/img.tar && sudo k3s ctr images import /tmp/img.tar || die "importing week-4-web:v2 failed"
  rm -f /tmp/img.tar
fi
if ! sudo k3s crictl images 2>/dev/null | grep -q 'ml-ai-infer.*v1'; then
  $DOCKER build -t ml-ai-infer:v1 -f capstone/ml-ai/service/Dockerfile capstone/ml-ai || die "the ml-ai-infer image build failed"
  $DOCKER save ml-ai-infer:v1 -o /tmp/img.tar && sudo k3s ctr images import /tmp/img.tar || die "importing ml-ai-infer:v1 failed"
  rm -f /tmp/img.tar
fi
sudo k3s crictl images | grep -E 'week-4-web|ml-ai-infer'

# ---------------------------------------------------------------- 10
step "10. First deploy of master (Week 7 README rebuild step 4)"
target="$(git rev-parse origin/master)"
for _ in $(seq 1 30); do
  out="$(./week-7/deploy.sh 2>&1)"; printf '%s\n' "$out" | tail -n 2
  [ "$(cat "$HOME/.deployed-commit" 2>/dev/null)" = "$target" ] && break
  printf '%s\n' "$out" | grep -q BLOCKED && die "deploy.sh says BLOCKED"
  sleep 20
done
[ "$(cat "$HOME/.deployed-commit" 2>/dev/null)" = "$target" ] || die "the first deploy didn't finish (see ~/deploy.log)"
ok "deployed ${target:0:7}"
for app in db web ml-infer; do
  kubectl wait --for=condition=Ready pod -l app="$app" --timeout=240s >/dev/null || die "$app didn't become Ready"
done
kubectl get pods -A

# ---------------------------------------------------------------- 11
step "11. Restore a backup (Week 9 README rebuild steps 2-4)"
mkdir -p "$HOME/backups" && chmod 700 "$HOME/backups"
newest="$(ls -1t "$HOME"/backups/db-*.dump 2>/dev/null | head -n 1 || true)"
if [ -n "$newest" ]; then
  ./week-9/restore.sh "$newest" || die "the restore failed"
else
  warn "no backup in ~/backups, so the database starts empty. Copy one from your PC (README step 4), then run ./week-9/restore.sh ~/backups/<file>"
fi

# ---------------------------------------------------------------- 12
step "12. Cron lines for the deploy and the backups (Week 7 and Week 9 READMEs)"
( crontab -l 2>/dev/null | grep -v 'week-7/deploy.sh' | grep -v 'week-9/backup.sh'
  echo "*/2 * * * * $REPO/week-7/deploy.sh >> $HOME/deploy.log 2>&1"
  echo "*/5 * * * * $REPO/week-9/backup.sh >> $HOME/backup.log 2>&1" ) | crontab -
crontab -l

# ---------------------------------------------------------------- 13
step "13. File modes (Week 8 README, Rebuild the VM side)"
touch "$HOME/deploy.log"
chmod 600 week-5/terraform.tfstate* "$HOME/deploy.log" "$HOME/.deployed-commit" 2>/dev/null
ok "state file, deploy log and deploy record are mode 600"

# ---------------------------------------------------------------- 14
step "14. ML & AI virtualenv from requirements.txt (track README Tools Available)"
[ -x "$HOME/ml-ai-venv/bin/python" ] || python3 -m venv "$HOME/ml-ai-venv"
"$HOME/ml-ai-venv/bin/pip" install -q --no-cache-dir -r capstone/ml-ai/requirements.txt || die "pip install from requirements.txt failed"
ok "$("$HOME/ml-ai-venv/bin/python" -c 'import sys, sklearn; print("Python", sys.version.split()[0], "scikit-learn", sklearn.__version__)')"

# ---------------------------------------------------------------- 15
step "15. Proof of life (capstone guide REBUILD.md, ML & AI row)"
cd capstone/ml-ai || exit 1
"$HOME/ml-ai-venv/bin/python" generate_data.py --seed 4031 --out /tmp/rebuild-incidents.csv
sha256sum /tmp/rebuild-incidents.csv data/incidents.csv
a="$(sha256sum < /tmp/rebuild-incidents.csv)"; b="$(sha256sum < data/incidents.csv)"
[ "$a" = "$b" ] && ok "same seed, same dataset" || die "the regenerated dataset doesn't match data/incidents.csv"
"$HOME/ml-ai-venv/bin/python" -c "import joblib; [print(t, type(joblib.load('models/%s.joblib' % t)).__name__) for t in ('category', 'severity')]" || die "the models didn't load"
ok "both models load"
cd "$REPO" || exit 1
ip="$(kubectl get service ml-infer -o jsonpath='{.spec.clusterIP}')"
url="http://$ip:9290"
if ! curl -s -m 3 "$url/health" >/dev/null 2>&1; then
  kubectl port-forward service/ml-infer 19290:9290 >/tmp/rebuild-pf.log 2>&1 &
  PF_PID=$!; sleep 4; url="http://127.0.0.1:19290"
fi
answer="$(curl -s -m 5 -X POST "$url/predict" -H 'Content-Type: application/json' -d '{"title":"Handheld scanner at Depot 4 will not sync"}')"
echo "$answer" | jq .
echo "$answer" | grep -q '"severity"' && echo "$answer" | grep -q '"confidence"' || die "the service didn't answer with a category, severity and confidence"
ok "one request returned a category, a severity and a confidence"

step "Done"
echo "Proof of life passed on $(hostname) at $(date -u '+%Y-%m-%d %H:%M UTC')."
echo "Close Ubuntu and open it again, so the docker group and KUBECONFIG apply to your shell."
echo "The full log is in ~/rebuild.log."
