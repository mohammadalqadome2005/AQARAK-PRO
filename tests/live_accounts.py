"""Authorized AQARAK demo roster. Passwords come only from the private CI secret.

The existing role-keyed secret predates retirement of the four legacy staff
logins. Its unchanged demo customer entry may supply the shared demo password
for this explicitly provisioned roster. After rotation, configure the secret
as a list of {username, email, password, role} records (or {"accounts": [...]}).
The private customer mqd05 is never assigned the shared demo password.
"""
import json
import os

ROSTER = {
    "ibrahim.momani": "admin",
    "nada.fayez": "manager", "tareq.tarawneh": "manager",
    "nada.shraideh": "employee", "aya.momani": "employee",
    "hamza.hiyari": "employee", "omar.majali": "employee",
    "jana.azzam": "employee", "nidal.shraideh": "employee",
    "jana.qudah": "employee", "yazan.ajarmeh": "employee",
    "maryam.majali": "employee", "omar.omari": "employee",
    "tareq.omari": "employee", "zaid.majali": "employee",
    "salma.shraideh": "accountant", "yousef.zuabi": "accountant",
    "yazan.omari": "accountant", "customer": "customer",
}
def configured_accounts():
    config = json.loads(os.environ.get("AQARAK_TEST_ACCOUNTS") or "{}")
    if isinstance(config, dict) and "accounts" in config:
        config = config["accounts"]
    if isinstance(config, dict):
        # Temporary compatibility with the old role-keyed demo secret.
        assert set(config) == {"admin", "manager", "employee", "accountant", "customer"}, "Configure private AQARAK_TEST_ACCOUNTS"
        customer = config["customer"]
        assert customer.get("username") == "customer" and customer.get("email") == "aqarak-customer@example.com", "Legacy secret does not contain the unchanged demo customer"
        password = customer.get("password")
        assert isinstance(password, str) and password, "Private demo credential missing"
        config = [
            {"username": username, "email": f"aqarak-{username}@example.com", "password": password, "role": role}
            for username, role in ROSTER.items()
        ]
    assert isinstance(config, list), "Private account configuration must be a list"
    assert all(isinstance(a, dict) and all(isinstance(a.get(k), str) and a[k] for k in ("username", "email", "password", "role")) for a in config), "Invalid private account configuration"
    names = [a["username"] for a in config]
    assert len(names) == len(set(names)), "Duplicate configured account"
    assert set(names) in (set(ROSTER), set(ROSTER) | {"mqd05"}), "Private secret must cover every current demo account, optionally the private customer"
    for a in config:
        name = a["username"]
        if name == "mqd05":
            assert a["role"] == "customer" and not a["email"].endswith("@example.com"), "Configure private customer credentials explicitly"
        else:
            assert a["role"] == ROSTER[name] and a["email"] == f"aqarak-{name}@example.com", "Account roster mismatch"
    if "mqd05" not in names:
        print("COVERAGE: 19 demo accounts required; private customer mqd05 not configured for automated password sign-in", flush=True)
    return config
