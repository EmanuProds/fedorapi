# Phase 1: third-party repos (Terra, RPM Fusion, COPRs, Docker CE).

if [ -d /var/lib/dnf/offline/packages ] && [ -n "$(ls -A /var/lib/dnf/offline/packages 2>/dev/null)" ]; then
  try_warn dnf5 offline clean
fi

if grep -q '^max_parallel_downloads=15' /etc/dnf/dnf.conf 2>/dev/null && grep -q '^fastestmirror=True' /etc/dnf/dnf.conf 2>/dev/null; then
  ok "dnf: tuning already applied — skipping"
else
  for kv in max_parallel_downloads=15 max_downloads_per_mirror=15 fastestmirror=True; do
    try_warn dnf config-manager setopt "$kv"
  done
  ok "dnf: tuning applied"
fi

if rpm -q terra-release >/dev/null 2>&1; then
  ok "terra-release already installed — skipping"
else
  dnf install -y --nogpgcheck --repofrompath "terra,https://repos.fyralabs.com/terra$FDC" terra-release terra-gpg-keys
fi

rpm -q rpmfusion-free-release >/dev/null 2>&1 || dnf install -y "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$FDC.noarch.rpm"
rpm -q rpmfusion-nonfree-release >/dev/null 2>&1 || dnf install -y "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$FDC.noarch.rpm"

if [ ! -f /etc/yum.repos.d/google-chrome.repo ]; then
  try_warn install -m 0644 /dev/stdin /etc/yum.repos.d/google-chrome.repo <<'EOF'
[google-chrome]
name=google-chrome
baseurl=https://dl.google.com/linux/chrome/rpm/stable/x86_64
enabled=1
gpgcheck=1
gpgkey=https://dl.google.com/linux/linux_signing_key.pub
EOF
fi

for copr in sneexy/zen-browser rivenirvana/morewaita-icon-theme chronoscrat/starship atim/resources atim/lazydocker; do
  repo_file="/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:${copr/\//\:}.repo"
  [ -f "$repo_file" ] && continue
  try_warn dnf --setopt=retries=20 copr enable -y "$copr" >/dev/null 2>&1
done

[ -f /etc/yum.repos.d/docker-ce.repo ] || try_warn dnf config-manager addrepo --overwrite --from-repofile=https://download.docker.com/linux/fedora/docker-ce.repo >/dev/null 2>&1
ok "repos ready"
