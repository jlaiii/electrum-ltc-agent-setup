# Electrum-LTC Agent Setup

> Headless, daemonized Electrum-LTC wallet setup for AI agents and automated systems running on Linux servers. No GUI. No multi-gig blockchain sync. ~50MB footprint.

## What This Is

A complete, reproducible setup for running an Electrum-LTC wallet as a background daemon with JSON-RPC and CLI control. Built because the standard pip install is broken and the docs are fragmented.

**Ideal for:**
- AI agents that need to receive, hold, and send Litecoin on command
- Automated payment systems
- Server-side hot wallets
- Scripts and bots

## Why Not Litecoin Core?

Litecoin Core downloads the entire blockchain (~150GB+). Electrum-LTC is SPV — it only downloads block headers (~50MB, growing slowly) while a remote server provides balance/UTXO data. You verify headers locally, so servers can't fake blocks. They *can* lie about your balance, but they *cannot* steal funds.

For a hot wallet that moves funds at your command, this is the sweet spot.

## Prerequisites

- Linux (tested on Ubuntu 22.04+)
- Python 3.8+
- `git`, `cmake`, `build-essential` (or equivalent C compiler)
- `curl`
- `pip3`

## Quick Start

```bash
git clone https://github.com/YOURNAME/electrum-ltc-agent-setup.git
cd electrum-ltc-agent-setup
chmod +x install.sh
./install.sh
```

The script will:
1. Check dependencies
2. Clone and build `libsecp256k1` (with recovery module — the part the pip package is missing)
3. Clone and install Electrum-LTC from source
4. Link the compiled crypto library
5. Install the `scrypt` package (fixes slow sync warnings)
6. Create a new SegWit wallet
7. Start the daemon and load the wallet
8. Print your first receiving address

## Manual Setup (if the script breaks)

### Step 1: Install System Dependencies

```bash
sudo apt update
sudo apt install -y git cmake build-essential python3-pip python3-venv curl
```

### Step 2: Build libsecp256k1

Electrum-LTC requires `libsecp256k1` with the ECDSA pubkey recovery module enabled. The pip package doesn't ship this. You must build it yourself.

```bash
cd /tmp
curl -sL https://github.com/bitcoin-core/secp256k1/archive/refs/tags/v0.3.2.tar.gz | tar xz
cd secp256k1-0.3.2
mkdir build && cd build
cmake .. -DBUILD_SHARED_LIBS=ON \
         -DSECP256K1_ENABLE_MODULE_RECOVERY=ON \
         -DSECP256K1_ENABLE_MODULE_ECDH=ON
make -j$(nproc)
```

Verify the recovery module is present:
```bash
nm -D /tmp/secp256k1-0.3.2/build/src/libsecp256k1.so.2.0.2 | grep recover
# Should show: secp256k1_ecdsa_recover, secp256k1_ecdsa_sign_recoverable, etc.
```

### Step 3: Install Electrum-LTC from Source

The pip package is stale. Build from GitHub:

```bash
cd /tmp
git clone https://github.com/pooler/electrum-ltc.git
cd electrum-ltc
pip3 install .
```

Install `scrypt` (fixes slow sync):
```bash
pip3 install scrypt
```

### Step 4: Link the Crypto Library

Find where electrum_ltc was installed:
```bash
python3 -c "import electrum_ltc; print(electrum_ltc.__path__[0])"
# e.g., /home/user/.local/lib/python3.11/site-packages/electrum_ltc
```

Copy the compiled library and create symlinks:
```bash
ELECTRUM_DIR=$(python3 -c "import electrum_ltc; print(electrum_ltc.__path__[0])")
cp /tmp/secp256k1-0.3.2/build/src/libsecp256k1.so.2.0.2 "$ELECTRUM_DIR/libsecp256k1.so.2"
ln -sf libsecp256k1.so.2 "$ELECTRUM_DIR/libsecp256k1.so.0"
ln -sf libsecp256k1.so.2 "$ELECTRUM_DIR/libsecp256k1.so"
```

Verify:
```bash
electrum-ltc --version
# Should output version without libsecp256k1 errors
```

### Step 5: Create Wallet

Electrum-LTC wallet creation requires `--offline` flag when the daemon isn't running:

```bash
mkdir -p ~/.electrum-ltc-wallets
electrum-ltc --offline create \
    -w ~/.electrum-ltc-wallets/default_wallet \
    --encrypt_file false \
    --seed_type segwit \
    -W ""
```

**Save the seed phrase it prints.** That is your backup. If you lose it, you lose the funds.

### Step 6: Start Daemon

```bash
electrum-ltc daemon -d
```

Load the wallet:
```bash
electrum-ltc load_wallet -w ~/.electrum-ltc-wallets/default_wallet
```

Check status:
```bash
electrum-ltc getinfo
```

### Step 7: Get Your First Address

```bash
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getunusedaddress
```

Output example: `ltc1qwh4ujtuppyngm67jn9rd9mccgmzh4e7euapdhq`

## AI-Friendly Commands

The daemon exposes everything via CLI. Here are the commands an AI agent needs:

### Receive
```bash
# Get a fresh unused address
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getunusedaddress
```

### Check Balance
```bash
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getbalance
# Output: {"confirmed": "0", "unconfirmed": "0"}
```

### Check Transaction History
```bash
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet history
```

### Send (two-step for safety)
```bash
# 1. Create a raw signed transaction (does NOT broadcast)
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet payto LTC_ADDRESS AMOUNT --fee 0.00001 --json

# 2. Broadcast the raw hex from step 1
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet broadcast RAW_HEX
```

### Check Daemon Status
```bash
electrum-ltc getinfo
```

## Python Agent Module

For programmatic control, use the included `ltc_wallet.py`:

```python
from ltc_wallet import LTCWallet

wallet = LTCWallet(wallet_path="~/.electrum-ltc-wallets/default_wallet")

# Get receiving address
addr = wallet.get_unused_address()
print(f"Send LTC here: {addr}")
# → Send LTC here: ltc1qwh4ujtuppyngm67jn9rd9mccgmzh4e7euapdhq

# Check balance
balance = wallet.get_balance()
print(f"Confirmed: {balance['confirmed']} LTC")
# → Confirmed: 0 LTC

# Send (returns txid if successful)
txid = wallet.send("ltc1recipientaddress...", 0.01)
print(f"Sent! TXID: {txid}")
```

See `ltc_wallet.py` for full implementation.

## Daemon Management

### Start
```bash
electrum-ltc daemon -d
```

### Stop
```bash
electrum-ltc daemon stop
```

### Restart
```bash
electrum-ltc daemon stop
electrum-ltc daemon -d
electrum-ltc load_wallet -w ~/.electrum-ltc-wallets/default_wallet
```

### Auto-start on boot (systemd)

See `electrum-ltc.service` in this repo. Install with:
```bash
sudo cp electrum-ltc.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable electrum-ltc
sudo systemctl start electrum-ltc
```

## Security Notes

- **This is a hot wallet.** The private key lives on the server. If the server is compromised, funds can be stolen. Only keep amounts you can afford to lose.
- **Backup your seed.** Write down the 12-word seed phrase somewhere secure. It's the only way to recover funds if this machine dies.
- **Firewall:** The daemon's RPC port (7778 by default) should NOT be exposed to the internet. Keep it localhost-only.
- **Encryption:** This setup creates an unencrypted wallet file for automation. If you want password protection, pass `-W YOURPASSWORD` during creation and include it in every command.

## Troubleshooting

### `libsecp256k1 library failed to load`
You didn't build with the recovery module. Rebuild with `-DSECP256K1_ENABLE_MODULE_RECOVERY=ON`.

### `Warning: package scrypt not available; synchronization could be very slow`
Run `pip3 install scrypt`.

### `Daemon not running`
Start it: `electrum-ltc daemon -d`

### Wallet creation hangs / times out
Use `--offline` flag: `electrum-ltc --offline create -w ...`

### `error: unrecognized arguments: start`
The daemon doesn't take a `start` subcommand. Just run `electrum-ltc daemon -d`.

## Files in This Repo

| File | Purpose |
|------|---------|
| `install.sh` | One-shot setup script |
| `ltc_wallet.py` | Python module for programmatic wallet control |
| `electrum-ltc.service` | systemd service file for auto-start |
| `README.md` | This doc |

## Credits

- [pooler/electrum-ltc](https://github.com/pooler/electrum-ltc) — The wallet itself
- [bitcoin-core/secp256k1](https://github.com/bitcoin-core/secp256k1) — The crypto library

## License

MIT. Do what you want. Keep your seed safe.
