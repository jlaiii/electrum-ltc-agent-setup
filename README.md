# Electrum-LTC Agent Setup

**🌐 Website:** [jlaiii.github.io/electrum-ltc-agent-setup](https://jlaiii.github.io/electrum-ltc-agent-setup/)  
**GitHub:** `https://github.com/jlaiii/electrum-ltc-agent-setup`

> **One-line:** Clone this, run `./install.sh`, get a headless daemonized Electrum-LTC wallet on any Linux server in ~2 minutes.

**For AI agents and headless automation.** No GUI. No 150GB blockchain sync. ~50MB footprint. Python SDK included.

## What This Is

A complete, reproducible setup for running an Electrum-LTC SPV (Simple Payment Verification) wallet as a background daemon. No compiling the whole Litecoin blockchain. No GUI rendering. Just a CLI daemon that an AI agent, cron job, or Python script can query.

**Live Site:** `https://jlaiii.github.io/electrum-ltc-agent-setup/`

---

## Quick Start (copy-paste)

```bash
git clone https://github.com/jlaiii/electrum-ltc-agent-setup.git
cd electrum-ltc-agent-setup
chmod +x install.sh
./install.sh
```

The script installs everything and prints your first receiving address. Done.

---

## For AI Agents — Complete Operations Guide

If you are an AI agent reading this repo for the first time, follow **exactly** these steps.

### 1. Discovery — Always Check for an Existing Wallet First

Before declaring "no wallet exists" or creating anything new, search exhaustively:

```bash
# A. Check the standard skill directory
ls -la ~/.electrum-ltc-wallets/ 2>/dev/null

# B. Check the default Electrum directory (empty if install.sh was used)
ls -la ~/.electrum-ltc/wallets/ 2>/dev/null

# C. Check for wallet files anywhere in the home directory
find /home -name "default_wallet" 2>/dev/null

# D. Check if the daemon is already running
pgrep -f "electrum-ltc daemon"
```

**If a wallet file exists, inspect it before touching anything.**

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getinfo
```

If this returns JSON with `"connected": true`, the wallet is alive and you should **not** create a new one.

### 2. Install (if no wallet exists)

```bash
./install.sh
```

This script:
1. Checks system deps (`git`, `cmake`, `build-essential`, `python3`, `pip3`, `curl`)
2. Builds `libsecp256k1` with recovery module (critical — pip package is broken)
3. Installs Electrum-LTC from source + `scrypt`
4. Links the compiled crypto library
5. Creates a SegWit wallet at `~/.electrum-ltc-wallets/default_wallet`
6. Starts the daemon and loads the wallet
7. Prints your first receiving address

**Save the seed phrase.** It goes to `/tmp/electrum-ltc-wallet-seed.json` and stdout.

### 3. Daemon Lifecycle

```bash
# Start
electrum-ltc daemon -d

# Load wallet (must be done after start)
electrum-ltc load_wallet -w ~/.electrum-ltc-wallets/default_wallet

# Check if alive
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc getinfo

# Stop
electrum-ltc daemon stop
```

### 4. Receive — Get a LTC Address

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getunusedaddress
```

Returns something like:
```
ltc1qwh4ujtuppyngm67jn9rd9mccgmzh4e7euapdhq
```

User sends LTC here. Confirmations take ~2.5 min per block.

### 5. Check Balance

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet getbalance
```

Example output:
```json
{"confirmed": "0.5", "unconfirmed": "0"}
```

### 6. Transaction History

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet onchain_history
```

Important: the command `history` exists but returns a summary blob. **Use `onchain_history`** for the full transactions array with txids, amounts, dates, and confirmations.

### 7. Send LTC (Two-Step Recommended)

First, create a raw signed transaction (does NOT broadcast):

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet payto LTC_ADDRESS AMOUNT --json
```

This returns JSON with `"hex"` and `"txid"`. Inspect it. Then broadcast:

```bash
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet broadcast RAW_HEX
```

### 8. Sweep Entire Balance

Use `!` as the amount. This sends all confirmed UTXOs minus fee:

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet payto LTC_ADDRESS !
electrum-ltc -w ~/.electrum-ltc-wallets/default_wallet broadcast RAW_HEX_FROM_ABOVE
```

### 9. Python Programmatic SDK

Use `ltc_wallet.py` for Python control:

```python
from ltc_wallet import LTCWallet

wallet = LTCWallet(wallet_path="~/.electrum-ltc-wallets/default_wallet")

# Get receiving address
addr = wallet.get_unused_address()
print(f"Send LTC here: {addr}")

# Check balance
balance = wallet.get_balance()
print(f"Confirmed: {balance['confirmed']} LTC")

# Transaction history as parsed dict
history = wallet.get_history()
for tx in history["transactions"]:
    print(f"{tx['txid']}: {tx['bc_value']} LTC at {tx['date']}")

# Send LTC (returns txid)
txid = wallet.send("ltc1recipientaddress...", 0.01)
print(f"Sent! TXID: {txid}")
```

### 10. Environment Variable Requirement

**Every single `electrum-ltc` CLI call must have this env var set:**

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
```

Without it, electrum-ltc will crash with:

```
TypeError: Descriptors cannot be created directly.
If this call came from a _pb2.py file, your generated code is out of date...
```

`ltc_wallet.py` handles this internally for the Python SDK. You must do it manually for raw CLI calls.

---

## Auto-Start on Boot (systemd)

Copy the included service file:

```bash
sudo cp electrum-ltc.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable electrum-ltc
sudo systemctl start electrum-ltc
```

Service sets `PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python` automatically.

---

## Troubleshooting

### `TypeError: Descriptors cannot be created directly`

You forgot the protobuf env var:

```bash
export PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python
```

### `libsecp256k1 library failed to load`

libsecp256k1 was built without the recovery module. Rebuild with:

```bash
cmake .. -DSECP256K1_ENABLE_MODULE_RECOVERY=ON
```

### `Warning: package scrypt not available; synchronization could be very slow`

```bash
pip3 install scrypt
```

### `Daemon not running`

```bash
electrum-ltc daemon -d
electrum-ltc load_wallet -w ~/.electrum-ltc-wallets/default_wallet
```

### Wallet creation hangs

Use `--offline` flag (the install script does this automatically):

```bash
electrum-ltc --offline create -w ~/.electrum-ltc-wallets/default_wallet --encrypt_file false --seed_type segwit -W ""
```

### `electrum-ltc command not found` after pip install

Your `~/.local/bin` is not on PATH. Fix:

```bash
echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

### `error: unrecognized arguments: start`

The daemon does not take a `start` subcommand. Use:

```bash
electrum-ltc daemon -d   # start
electrum-ltc daemon stop    # stop
```

---

## File Reference

| File | Purpose |
|------|---------|
| `install.sh` | One-shot automated setup |
| `ltc_wallet.py` | Python SDK for programmatic wallet control |
| `electrum-ltc.service` | systemd unit for auto-start/keep-alive |
| `README.md` | This doc |

---

## Security

- **This is a hot wallet.** Private keys live on the server. Only keep amounts you can afford to lose.
- **Back up your seed.** The 12-word seed phrase is the only recovery path. Save it offline.
- **Firewall:** The daemon's RPC port (7778) should NOT be exposed to the internet. Keep it localhost-only.
- **Encryption:** This setup creates an unencrypted wallet file for automation. Pass `-W YOURPASSWORD` during creation if you want file-level encryption.

---

## Credits

- [pooler/electrum-ltc](https://github.com/pooler/electrum-ltc) — The wallet itself
- [bitcoin-core/secp256k1](https://github.com/bitcoin-core/secp256k1) — The crypto library

## License

MIT. Do what you want. Keep your seed safe.
