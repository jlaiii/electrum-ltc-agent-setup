"""Electrum-LTC Wallet Controller for AI Agents

A thin Python wrapper around the electrum-ltc CLI for programmatic
wallet operations: receive, check balance, send, and get transaction history.

Requires the Electrum-LTC daemon to be running.

Environment:
    Set PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION=python before any
    CLI invocation, or electrum-ltc will crash with protobuf errors.
"""
import subprocess
import json
import os
import re
from typing import Optional, Dict, Any, List

class LTCWallet:
    def __init__(self, wallet_path: str = "~/.electrum-ltc-wallets/default_wallet"):
        self.wallet_path = os.path.expanduser(wallet_path)
        self._env = os.environ.copy()
        self._env["PROTOCOL_BUFFERS_PYTHON_IMPLEMENTATION"] = "python"
        self._check_daemon()

    def _check_daemon(self):
        """Verify the daemon is running."""
        try:
            result = subprocess.run(
                ["electrum-ltc", "getinfo"],
                capture_output=True, text=True, timeout=10,
                env=self._env
            )
            if result.returncode != 0 or "connected" not in result.stdout:
                raise RuntimeError(
                    "Electrum-LTC daemon is not running. "
                    "Start it first: electrum-ltc daemon -d"
                )
        except FileNotFoundError:
            raise RuntimeError(
                "electrum-ltc command not found. "
                "Run: pip3 install . (from electrum-ltc source)"
            )

    def _run(self, *args: str, wallet: bool = True) -> str:
        """Run an electrum-ltc CLI command and return stdout."""
        cmd = ["electrum-ltc"]
        if wallet:
            cmd += ["-w", self.wallet_path]
        cmd += list(args)

        result = subprocess.run(
            cmd,
            capture_output=True, text=True, timeout=120,
            env=self._env
        )
        if result.returncode != 0:
            raise RuntimeError(f"Command failed: {' '.join(cmd)}\nstderr: {result.stderr.strip()}")
        return result.stdout.strip()

    def get_unused_address(self) -> str:
        """Get a fresh, unused receiving address."""
        output = self._run("getunusedaddress")
        # Filter for ltc1... or L... or M... addresses
        match = re.search(r"(?:ltc1|[LM])[a-zA-Z0-9]+", output)
        if match:
            return match.group(0)
        return output.strip()

    def get_balance(self) -> Dict[str, str]:
        """Return confirmed/unconfirmed balance as dict."""
        output = self._run("getbalance")
        try:
            return json.loads(output)
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse balance output: {output}")

    def get_history(self) -> Dict[str, Any]:
        """Return full transaction history dict (summary + transactions).

        Uses 'onchain_history' — 'history' alone returns summary blob only.
        """
        output = self._run("onchain_history")
        try:
            return json.loads(output)
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse history output: {output}")

    def list_addresses(self) -> List[str]:
        """Return all addresses in the wallet."""
        output = self._run("listaddresses")
        try:
            data = json.loads(output)
            if isinstance(data, list):
                return data
            return []
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse address list: {output}")

    def create_transaction(self, address: str, amount: float, fee: Optional[float] = None) -> Dict[str, Any]:
        """Create (but do NOT broadcast) a raw transaction.

        Returns dict with keys like: hex, txid, complete (bool).
        """
        cmd = ["payto", address, str(amount), "--json"]
        if fee:
            cmd += ["--fee", str(fee)]
        output = self._run(*cmd)
        try:
            return json.loads(output)
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse payto output: {output}")

    def broadcast(self, raw_hex: str) -> str:
        """Broadcast a raw signed transaction hex.
        Returns the txid on success.
        """
        output = self._run("broadcast", raw_hex)
        try:
            data = json.loads(output)
            if isinstance(data, list) and len(data) >= 1:
                return data[0]  # txid string
            elif isinstance(data, str):
                return data
            else:
                return json.dumps(data)
        except json.JSONDecodeError:
            # Sometimes it returns a bare txid string
            return output.strip()

    def send(self, address: str, amount: float, fee: Optional[float] = None) -> str:
        """All-in-one send: create raw tx, then broadcast.

        Args:
            address: Destination LTC address
            amount: Amount in LTC (e.g., 0.01). Use '!' to sweep entire balance.
            fee: Optional fee in LTC per KB

        Returns:
            Transaction ID
        """
        tx = self.create_transaction(address, amount, fee)
        if not tx.get("complete"):
            raise RuntimeError(f"Transaction incomplete: {tx}")

        raw_hex = tx.get("hex", "")
        if not raw_hex:
            raise RuntimeError(f"No raw hex in transaction: {tx}")

        return self.broadcast(raw_hex)

    def get_address_balance(self, address: str) -> Dict[str, str]:
        """Get balance for a specific address (via listunspent + sum)."""
        output = self._run("listunspent")
        try:
            utxos = json.loads(output)
            confirmed = sum(
                float(u.get("value_str", 0)) for u in utxos
                if not u.get("is_frozen") and u.get("address") == address
            )
            return {"confirmed": str(confirmed)}
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse listunspent output: {output}")

    def sync_status(self) -> Dict[str, Any]:
        """Return daemon/network sync status."""
        output = self._run("getinfo", wallet=False)
        try:
            return json.loads(output)
        except json.JSONDecodeError:
            raise RuntimeError(f"Could not parse getinfo output: {output}")


# --- CLI usage example ---
if __name__ == "__main__":
    import sys

    wallet = LTCWallet()

    if len(sys.argv) < 2:
        print("Usage:")
        print("  python ltc_wallet.py address       → get unused address")
        print("  python ltc_wallet.py balance      → check balance")
        print("  python ltc_wallet.py send ADDR AMT → send LTC")
        print("  python ltc_wallet.py history      → tx history (onchain)")
        print("  python ltc_wallet.py addresses    → list all addresses")
        print("  python ltc_wallet.py status       → daemon status")
        sys.exit(0)

    cmd = sys.argv[1]

    if cmd == "address":
        print(wallet.get_unused_address())

    elif cmd == "balance":
        bal = wallet.get_balance()
        print(f"Confirmed: {bal.get('confirmed', '0')} LTC")
        print(f"Unconfirmed: {bal.get('unconfirmed', '0')} LTC")

    elif cmd == "history":
        data = wallet.get_history()
        summary = data.get("summary", {})
        flow = summary.get("flow", {})
        print(f"Total incoming: {flow.get('LTC_incoming', '0')} LTC")
        print(f"Total outgoing: {flow.get('LTC_outgoing', '0')} LTC")
        for tx in data.get("transactions", []):
            txid = tx.get("txid", "?")
            value = tx.get("bc_value", "0")
            date = tx.get("date", "?")
            incoming = "→" if tx.get("incoming") else "←"
            print(f"  {incoming} {date} | {value} LTC | {txid}")

    elif cmd == "addresses":
        for addr in wallet.list_addresses():
            print(addr)

    elif cmd == "send":
        if len(sys.argv) < 4:
            print("Usage: python ltc_wallet.py send <address> <amount>")
            sys.exit(1)
        addr, amt = sys.argv[2], sys.argv[3]
        txid = wallet.send(addr, float(amt))
        print(f"Broadcasted! TXID: {txid}")

    elif cmd == "status":
        info = wallet.sync_status()
        print(f"Connected: {info.get('connected')}")
        print(f"Server: {info.get('server')}")
        print(f"Server height: {info.get('server_height')}")
        print(f"Blockchain height: {info.get('blockchain_height')}")
        print(f"Version: {info.get('version')}")

    else:
        print(f"Unknown command: {cmd}")
        sys.exit(1)
