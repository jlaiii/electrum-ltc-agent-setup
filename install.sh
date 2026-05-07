#!/usr/bin/env bash
set -euo pipefail

# ---------------------------------------------------------------------------
# Electrum-LTC Agent Setup — headless SPV wallet for AI agents and servers
# ---------------------------------------------------------------------------
# IMPORTANT: If electrum-ltc crashes with protobuf errors at runtime,
# export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python before every call.
# This script handles the install; your runtime env must handle the export.
# ---------------------------------------------------------------------------

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

WALLET_DIR="${HOME}/.electrum-ltc-wallets"
WALLET_NAME="default_wallet"
WALLET_PATH="${WALLET_DIR}/${WALLET_NAME}"
SECP256K1_TAG="v0.3.2"
ELECTRUM_LTC_REPO="https://github.com/pooler/electrum-ltc.git"
SECP256K1_REPO="https://github.com/bitcoin-core/secp256k1"

log_info() { echo -e "${GREEN}[INFO]${NC} $1"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $1"; }

check_deps() {
    log_info "Checking system dependencies..."
    local missing=()
    for cmd in git cmake python3 pip3 curl make gcc; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing+=("$cmd")
        fi
    done
    if [ ${#missing[@]} -gt 0 ]; then
        log_err "Missing dependencies: ${missing[*]}"
        log_info "Install with: sudo apt update && sudo apt install -y git cmake build-essential python3-pip python3-venv curl"
        exit 1
    fi
    log_info "All dependencies present."
}

build_secp256k1() {
    log_info "Building libsecp256k1 (with recovery module)..."
    local build_dir="/tmp/secp256k1-build"
    rm -rf "$build_dir"
    git clone --depth 1 --branch "$SECP256K1_TAG" "$SECP256K1_REPO" "$build_dir"
    cd "$build_dir"
    mkdir build && cd build
    cmake .. \
        -DBUILD_SHARED_LIBS=ON \
        -DSECP256K1_ENABLE_MODULE_RECOVERY=ON \
        -DSECP256K1_ENABLE_MODULE_ECDH=ON
    make -j"$(nproc)"
    
    # Verify recovery module is present
    local sofile
    sofile=$(find . -maxdepth 2 -name "libsecp256k1.so*" | head -n1)
    if [ -z "$sofile" ] || ! nm -D "$sofile" | grep -q "secp256k1_ecdsa_sign_recoverable"; then
        log_err "libsecp256k1 built without recovery module. Aborting."
        exit 1
    fi
    
    echo "$build_dir"
}

install_electrum() {
    log_info "Installing Electrum-LTC from source..."
    local repo_dir="/tmp/electrum-ltc-src"
    rm -rf "$repo_dir"
    git clone --depth 1 "$ELECTRUM_LTC_REPO" "$repo_dir"
    cd "$repo_dir"
    pip3 install . || pip3 install --break-system-packages . 2>&1 || pip3 install --user . >&1
    pip3 install scrypt || pip3 install --break-system-packages scrypt 2>&1 || pip3 install --user scrypt >&1
    
    # Verify install
    if ! command -v electrum-ltc >/dev/null 2>&1; then
        log_warn "electrum-ltc not on PATH after pip install."
        log_warn "Common cause: ~/.local/bin is missing from PATH."
        log_warn "Checking ~/.local/bin..."
        if [ -f "$HOME/.local/bin/electrum-ltc" ]; then
            log_info "Found at ~/.local/bin/electrum-ltc"
            log_warn "Add to PATH: echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.bashrc"
            export PATH="$HOME/.local/bin:$PATH"
        fi
    fi

    if ! command -v electrum-ltc >/dev/null 2>&1; then
        log_err "electrum-ltc command STILL not found after install."
        log_err "Check pip output above for errors, or use a venv:"
        log_err "  python3 -m venv ~/electrum-venv && source ~/electrum-venv/bin/activate && pip3 install ."
        exit 1
    fi
    log_info "Electrum-LTC installed."
}

link_crypto_lib() {
    local secp_build_dir="$1"
    log_info "Linking libsecp256k1 into electrum-ltc..."
    
    # Find electrum_ltc install path
    local electrum_dir
    electrum_dir=$(python3 -c "import electrum_ltc; print(electrum_ltc.__path__[0])" 2>/dev/null)
    if [ -z "$electrum_dir" ]; then
        log_err "Could not find electrum_ltc install path."
        exit 1
    fi
    
    local sofile
    sofile=$(find "$secp_build_dir/build/src" -maxdepth 1 -name "libsecp256k1.so*" | sort -V | tail -n1)
    if [ -z "$sofile" ]; then
        log_err "Could not find compiled libsecp256k1.so"
        exit 1
    fi
    
    cp "$sofile" "$electrum_dir/libsecp256k1.so.2"
    ln -sf libsecp256k1.so.2 "$electrum_dir/libsecp256k1.so.0"
    ln -sf libsecp256k1.so.2 "$electrum_dir/libsecp256k1.so"
    
    # Test
    if electrum-ltc --version >/dev/null 2>&1; then
        log_info "libsecp256k1 linked successfully."
    else
        log_err "electrum-ltc still failing after linking."
        exit 1
    fi
}

create_wallet() {
    log_info "Creating wallet: ${WALLET_PATH}"
    mkdir -p "$WALLET_DIR"
    
    if [ -f "$WALLET_PATH" ]; then
        log_warn "Wallet already exists. Skipping creation."
        return
    fi
    
    # Create offline (daemon not running yet)
    # Seed output goes to stderr in some versions; capture both
    local output
    set +e
    output=$(electrum-ltc --offline create \
        -w "$WALLET_PATH" \
        --encrypt_file false \
        --seed_type segwit \
        -W "" 2>&1)
    local rc=$?
    set -e
    
    if [ $rc -ne 0 ]; then
        log_err "Wallet creation failed with exit code $rc"
        log_err "Output: $output"
        exit 1
    fi
    
    echo "$output" | tee /tmp/electrum-ltc-wallet-seed.json
    
    log_warn "=================================================================="
    log_warn " SAVE THE SEED PHRASE ABOVE. IT IS THE ONLY WAY TO RECOVER FUNDS."
    log_warn "=================================================================="
}

start_daemon() {
    log_info "Starting Electrum-LTC daemon..."
    
    # Kill any existing
    pkill -f "electrum-ltc daemon" >/dev/null 2>&1 || true
    sleep 2
    
    # Export protobuf fix for daemon launch
    export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
    electrum-ltc daemon -d >/dev/null 2>&1
    sleep 3
    
    electrum-ltc load_wallet -w "$WALLET_PATH" >/dev/null 2>&1 || true
    
    local status
    status=$(PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc getinfo 2>/dev/null || echo "")
    if echo "$status" | grep -q '"connected"'; then
        log_info "Daemon connected to network."
    else
        log_warn "Daemon started but getinfo failed. Check manually with:"
        echo "  PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc getinfo"
    fi
}

show_address() {
    local addr
    addr=$(PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc -w "$WALLET_PATH" getunusedaddress 2>/dev/null || echo "ERROR")
    if [ "$addr" != "ERROR" ]; then
        log_info "First receiving address: ${addr}"
    else
        log_warn "Could not fetch address. Try manually:"
        echo "  PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc -w ${WALLET_PATH} getunusedaddress"
    fi
}

main() {
    log_info "=== Electrum-LTC Agent Setup ==="
    
    check_deps
    
    local secp_dir
    secp_dir=$(build_secp256k1)
    
    install_electrum
    link_crypto_lib "$secp_dir"
    create_wallet
    start_daemon
    show_address
    
    log_info "Setup complete!"
    log_info "Wallet path: ${WALLET_PATH}"
    log_info "Daemon PID: $(pgrep -f 'electrum-ltc daemon' || echo 'unknown')"
    log_info "Seed backup: /tmp/electrum-ltc-wallet-seed.json"
    echo ""
    log_info "Quick test:"
    echo "  PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc -w ${WALLET_PATH} getinfo"
    echo "  PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python electrum-ltc -w ${WALLET_PATH} getbalance"
    echo ""
    echo "Python module:"
    echo "  from ltc_wallet import LTCWallet"
    echo "  w = LTCWallet('${WALLET_PATH}')"
    echo "  print(w.get_unused_address())"
}

main "$@"
