# Rebuild Gaps: ML & AI track

The track asks for the whole stack to be rebuilt on a fresh machine using only this repo, with every gap written down. I finished the rebuild on 2026-12-13, on a fresh Ubuntu 26.04 install from a fresh clone, and the proof of life passed (`evidence/rebuild-proof-of-life.txt`). These are the things that didn't go the way the README said they would.

| # | Gap | What I did about it | Fixed in the repo? |
|---|---|---|---|
| 1 | The rebuild was supposed to be on a new VirtualBox VM. On my PC Windows keeps Hyper-V on, and under Hyper-V the VirtualBox VM got almost no CPU time, so k3s on it couldn't even restart | Rebuilt on Ubuntu 26.04 in WSL2 instead. It's still a fresh install with nothing on it but the repo | Yes, the README steps are for WSL2 now |
| 2 | k3s never finished starting on WSL. WSL had dropped to its fallback network mode (`wslinfo --networking-mode` says `consomme`), and in that mode 127.0.0.1 doesn't reach k3s, so k3s couldn't reach itself | Set `bind-address` in `/etc/rancher/k3s/config.yaml` to the machine's own IPv4 address, restarted k3s, and pointed `~/.kube/config` at the same address. My first try, `bind-address: 0.0.0.0`, did not work | Yes, step 3 of `rebuild/fresh-vm.sh` and the RUNBOOK table |
| 3 | The newest database backup I had off the old VM was from November 5, so anything added after that, like the Week 10 load test tickets, isn't in the rebuilt database (it has 3 tickets) | Restored the November 5 backup. The app and the checks don't depend on those rows | No. The fix is copying backups off the machine more often, which is a habit and not a file |
| 4 | `week-5/terraform.tfvars` isn't in git on purpose, so the old passwords are gone | The rebuild makes new random ones. That's fine because the database comes back from a dump, not from the old volume | Yes, `rebuild/fresh-vm.sh` makes the file |
| 5 | Newer tools got installed than the old VM had, for example k3s v1.37.3+k3s1 (the old VM had v1.36.4) | Nothing broke. The Python packages are pinned in `requirements.txt`, so the saved models still load | No change needed |
| 6 | `gh auth login` has to be done by hand with a code in the browser, a script can't do it | Did it once before the rebuild steps | Yes, it's step 3 in the README |
| 7 | I did the first pass step by step while I was working out gaps 1 and 2, and only after that collected the steps into `rebuild/fresh-vm.sh` | Ran `rebuild/fresh-vm.sh` on the same machine afterward. It finished and the proof of life passed, but it hasn't been run on a second fresh install | Partly |
| 8 | The first deploy on WSL timed out twice with "context deadline exceeded". The Prometheus node exporter pod couldn't start because `/` isn't a shared mount on WSL | Ran `sudo mount --make-rshared /`, added it as a boot command in `/etc/wsl.conf`, and the next deploy went through | Yes, step 3 of `rebuild/fresh-vm.sh` and the RUNBOOK table |

## What I'd do differently

Rebuild earlier. The biggest gaps had nothing to do with my code, they were about the machine under it, and I only found them because the old VM died the week it was all due.
