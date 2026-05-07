#!/bin/bash

set -euo pipefail
IFS=$'\n\t'

########################################
# COLOUR FUNCTIONS
########################################

echo_colour_bold() {
    local newline=true

    if [[ "${1:-}" == "-n" ]]; then
        newline=false
        shift
    fi

    local colour="$1"
    shift

    local text="$*"
    local code

    case "$colour" in
        black) code=30 ;;
        red) code=31 ;;
        green) code=32 ;;
        yellow) code=33 ;;
        blue) code=34 ;;
        magenta) code=35 ;;
        cyan) code=36 ;;
        white) code=37 ;;
        *)
            echo "Unknown colour: $colour"
            return 1
            ;;
    esac

    if [[ "$newline" == false ]]; then
        echo -ne "\e[1;${code}m${text}\e[0m"
    else
        echo -e "\e[1;${code}m${text}\e[0m"
    fi
}

echo_header() {
    echo_colour_bold blue "$@"
}

echo_status() {
    echo_colour_bold green "$@"
}

########################################
# VARIABLES
########################################

TARGET_DIRECTORY="/root/software"
BACKUP_DIRECTORY="${TARGET_DIRECTORY}/backup"

GO_VERSION="1.24.2"

TRIVY_VERSION="0.60.0"
GRYPE_VERSION="0.90.0"
KUBEBENCH_VERSION="0.10.4"
KUBESCAPE_VERSION="3.0.31"
POLARIS_VERSION="9.6.2"
PEIRATES_VERSION="1.1.25"
KUBISCAN_VERSION="1.6"
CHISEL_VERSION="1.10.1"
PSPY_VERSION="1.2.1"
CDK_VERSION="1.5.5"
KUBESCORE_VERSION="1.19.0"

ENCRYPTION_PASSWORD="C0nv0lution(*)"

RANDOM_SEED_GENERATED=$(
    tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 20
)

########################################
# PREPARE DIRECTORIES
########################################

mkdir -p "$TARGET_DIRECTORY"
mkdir -p "$BACKUP_DIRECTORY"

########################################
# INSTALL HELPERS
########################################

download_file() {
    local url="$1"
    local output="$2"

    wget \
        --quiet \
        --tries=3 \
        --timeout=20 \
        "$url" \
        -O "$output"
}

install_deb() {
    local package_path="$1"

    dpkg -i "$package_path" > /dev/null
}

extract_archive() {
    local archive="$1"
    local destination="$2"
    local strip="${3:-false}"

    mkdir -p "$destination"

    if [[ "$archive" =~ \.tar\.gz$ || "$archive" =~ \.tar\.xz$ ]]; then

        if [[ "$strip" == "true" ]]; then
            tar \
                --strip-components=1 \
                -xf "$archive" \
                -C "$destination"
        else
            tar -xf "$archive" -C "$destination"
        fi

    elif [[ "$archive" =~ \.zip$ ]]; then

        unzip -q "$archive" -d "$destination"

    else
        echo "Unsupported archive format"
        return 1
    fi
}

encrypt_backup() {
    local file="$1"

    gpg \
        --batch \
        --yes \
        --passphrase "$ENCRYPTION_PASSWORD" \
        -c "$file"

    rm -f "$file"
}

install_tool() {

    local name="$1"
    local url="$2"
    local type="$3"
    local strip="${4:-false}"
    local encrypt="${5:-false}"

    local filename
    filename=$(basename "$url")

    local filepath="${TARGET_DIRECTORY}/${filename}"

    echo_status "Downloading ${name}"
    download_file "$url" "$filepath"

    case "$type" in

        deb)
            echo_status "Installing ${name}"
            install_deb "$filepath"
            ;;

        archive)
            echo_status "Extracting ${name}"

            local extract_path="${TARGET_DIRECTORY}/${name}"

            rm -rf "$extract_path"

            extract_archive \
                "$filepath" \
                "$extract_path" \
                "$strip"
            ;;

        script)
            chmod +x "$filepath"
            ;;

        binary)
            chmod +x "$filepath"
            ;;

        *)
            echo "Unsupported install type"
            return 1
            ;;
    esac

    mv "$filepath" "$BACKUP_DIRECTORY/"

    if [[ "$encrypt" == "true" ]]; then
        encrypt_backup "${BACKUP_DIRECTORY}/${filename}"
    fi
}

########################################
# GARBLE BUILD
########################################

garble_build() {

    local tool_name="$1"

    local original_directory
    original_directory="$(pwd)"

    echo_status "Garbling ${tool_name}"

    cd "${TARGET_DIRECTORY}/${tool_name}"

    garble \
        --seed="$RANDOM_SEED_GENERATED" \
        build \
        -trimpath \
        -ldflags="-s -w" \
        -o "${TARGET_DIRECTORY}/${tool_name}.elf"

    cd "$original_directory"

    rm -rf "${TARGET_DIRECTORY:?}/${tool_name}"
}

########################################
# SYSTEM UPDATE
########################################

clear

echo_header "Updating repositories"
apt update

echo_header "Upgrading packages"
apt full-upgrade -y

########################################
# BASE PACKAGES
########################################

echo_header "Installing base packages"

apt install -y \
    kali-linux-core \
    wget \
    curl \
    git \
    nano \
    zip \
    unzip \
    tar \
    gzip \
    xz-utils \
    file \
    which \
    net-tools \
    iproute2 \
    iputils-ping \
    tcpdump \
    openssl \
    gnupg2 \
    openssh-client \
    nmap \
    build-essential \
    python3 \
    python3-pip \
    python3-venv

########################################
# PYTHON SANDBOX
########################################

echo_header "Creating Python sandbox"

mkdir -p "${TARGET_DIRECTORY}/python-sandbox"

python3 -m venv \
    "${TARGET_DIRECTORY}/python-sandbox/venv"

"${TARGET_DIRECTORY}/python-sandbox/venv/bin/pip" install -q \
    requests \
    cryptography \
    bcrypt

########################################
# GO INSTALLATION
########################################

echo_header "Installing Go"

GO_ARCHIVE="go${GO_VERSION}.linux-amd64.tar.gz"

download_file \
    "https://go.dev/dl/${GO_ARCHIVE}" \
    "${TARGET_DIRECTORY}/${GO_ARCHIVE}"

rm -rf /usr/local/go

tar \
    -C /usr/local \
    -xzf "${TARGET_DIRECTORY}/${GO_ARCHIVE}"

export PATH=$PATH:/usr/local/go/bin
export PATH=$PATH:/root/go/bin

echo 'export PATH=$PATH:/usr/local/go/bin' >> /root/.bashrc
echo 'export PATH=$PATH:/root/go/bin' >> /root/.bashrc

mv \
    "${TARGET_DIRECTORY}/${GO_ARCHIVE}" \
    "${BACKUP_DIRECTORY}/"

########################################
# GARBLE
########################################

echo_header "Installing garble"

go install mvdan.cc/garble@latest

########################################
# SECURITY TOOLS
########################################

echo_header "Installing security tools"

# Trivy
install_tool \
    "trivy" \
    "https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.deb" \
    "deb"

# Grype
install_tool \
    "grype" \
    "https://github.com/anchore/grype/releases/download/v${GRYPE_VERSION}/grype_${GRYPE_VERSION}_linux_amd64.deb" \
    "deb"

# kube-bench
install_tool \
    "kube-bench" \
    "https://github.com/aquasecurity/kube-bench/releases/download/v${KUBEBENCH_VERSION}/kube-bench_${KUBEBENCH_VERSION}_linux_amd64.deb" \
    "deb"

# kubescape
install_tool \
    "kubescape" \
    "https://github.com/kubescape/kubescape/releases/download/v${KUBESCAPE_VERSION}/kubescape-ubuntu-latest.tar.gz" \
    "archive"

# Polaris
install_tool \
    "polaris" \
    "https://github.com/FairwindsOps/polaris/releases/download/${POLARIS_VERSION}/polaris_linux_amd64.tar.gz" \
    "archive"

# Peirates
install_tool \
    "peirates" \
    "https://github.com/inguardians/peirates/releases/download/v${PEIRATES_VERSION}/peirates-linux-amd64.tar.xz" \
    "archive"

# KubiScan
install_tool \
    "KubiScan" \
    "https://github.com/cyberark/KubiScan/archive/refs/tags/v${KUBISCAN_VERSION}.tar.gz" \
    "archive" \
    true

########################################
# KUBISCAN VENV
########################################

python3 -m venv "${TARGET_DIRECTORY}/KubiScan/venv"

"${TARGET_DIRECTORY}/KubiScan/venv/bin/pip" install -q \
    -r "${TARGET_DIRECTORY}/KubiScan/requirements.txt"

########################################
# CHISEL
########################################

install_tool \
    "chisel" \
    "https://github.com/jpillora/chisel/archive/refs/tags/v${CHISEL_VERSION}.tar.gz" \
    "archive" \
    true \
    true

garble_build "chisel"

########################################
# PSPY
########################################

install_tool \
    "pspy" \
    "https://github.com/DominicBreuker/pspy/archive/refs/tags/v${PSPY_VERSION}.tar.gz" \
    "archive" \
    true \
    true

garble_build "pspy"

########################################
# CDK
########################################

install_tool \
    "cdk" \
    "https://github.com/cdk-team/CDK/archive/refs/tags/v${CDK_VERSION}.tar.gz" \
    "archive" \
    true

mv \
    "${TARGET_DIRECTORY}/cdk/cmd/cdk/cdk.go" \
    "${TARGET_DIRECTORY}/cdk/cdk.go"

garble_build "cdk"

########################################
# DEEPCE
########################################

install_tool \
    "deepce" \
    "https://github.com/stealthcopter/deepce/raw/main/deepce.sh" \
    "script"

########################################
# ADDITIONAL FILES
########################################

echo_header "Downloading additional tooling"

download_file \
    "https://raw.githubusercontent.com/cyberark/kubernetes-rbac-audit/refs/heads/master/ExtensiveRoleCheck.py" \
    "${TARGET_DIRECTORY}/ExtensiveRoleCheck.py"

download_file \
    "https://github.com/zegl/kube-score/releases/download/v${KUBESCORE_VERSION}/kube-score_${KUBESCORE_VERSION}_linux_amd64" \
    "${TARGET_DIRECTORY}/kube-score_${KUBESCORE_VERSION}_linux_amd64.elf"

chmod +x \
    "${TARGET_DIRECTORY}/kube-score_${KUBESCORE_VERSION}_linux_amd64.elf"

########################################
# COMPLETE
########################################

echo_header "Installation completed successfully"
