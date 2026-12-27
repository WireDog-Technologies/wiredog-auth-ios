"""Makes the shared test files with an implementation independent of the apps.

Every secret and password here is made up. Needs: pip install cryptography argon2-cffi
"""
import base64, json, pathlib, sys, zlib

from argon2.low_level import Type, hash_secret_raw
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "Core/Tests/WAuthCoreTests/Fixtures")
PASSWORD = "maple river lantern orbit copper meadow"
b64 = lambda data: base64.b64encode(data).decode()
canonical = lambda value: json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


def entry(number, issuer, account, **more):
    value = {
        "id": f"00000000-0000-4000-8000-{number:012d}", "revision": 1, "modified": 1800000000000,
        "origin": "11111111-1111-4111-8111-111111111111", "created": 1800000000000, "issuer": issuer,
        "account": account, "note": "", "secret": b64(f"made-up-test-secret-{number}".encode()), "kind": "totp",
        "algorithm": "SHA1", "digits": 6, "period": 30, "counter": 0, "pinned": False, "position": float(number) + 0.5,
        "purged": False,
    }
    value.update(more)
    return value


RECORDS = [
    entry(1, "GitHub", "sample@example.com", pinned=True, websites=["github.com", "example.com"]),
    entry(2, "Credit union", "Checking", algorithm="SHA256", digits=8, period=60),
    entry(3, "Caf\u00e9", "sample@example.com", aFieldFromTheFuture={"nested": [1, "two"]}),
]


# The same list as test builds wrote it, with one address in `website`.
SINGLE_WEBSITE = [{**{k: v for k, v in RECORDS[0].items() if k != "websites"}, "website": "github.com"}, *RECORDS[1:]]


def backup(records):
    salt, iterations, memory_kib, created = bytes(range(16)), 1, 8192, 1800000000000
    key = hash_secret_raw(PASSWORD.encode(), salt, iterations, memory_kib, 1, 32, Type.ID)
    aad = f"wiredog-authenticator-backup|1|{created}|argon2id|{b64(salt)}|{iterations}|{memory_kib * 1024}"
    nonce = bytes(range(12))
    sealed = nonce + AESGCM(key).encrypt(nonce, canonical({"records": records}), aad.encode())
    return canonical({
        "format": "wiredog-authenticator-backup", "version": 1, "created": created, "cipher": "AES-256-GCM",
        "kdf": {"name": "argon2id", "salt": b64(salt), "iterations": iterations, "memoryBytes": memory_kib * 1024},
        "data": b64(sealed),
    })


def transfer():
    secret = bytes(range(32))
    key = HKDF(hashes.SHA256(), 32, b"", b"wiredog-authenticator-move-1").derive(secret)
    deflate = zlib.compressobj(wbits=-15)
    packed = deflate.compress(canonical({"records": RECORDS})) + deflate.flush()
    nonce = bytes(range(12, 24))
    sealed = nonce + AESGCM(key).encrypt(nonce, packed, f"wdauth-part:1:{len(RECORDS)}".encode())
    size = 100
    total = (len(sealed) + size - 1) // size
    parts = [f"wdauth-part:1:{len(RECORDS)}:{i}:{total}:{b64(sealed[i * size:(i + 1) * size])}" for i in range(total)]
    return "\n".join(["wdauth-move:1:" + b64(secret)] + parts) + "\n"


def google():
    def varint(n):
        out = bytearray()
        while True:
            out.append((n & 0x7F) | (0x80 if n > 0x7F else 0))
            n >>= 7
            if not n:
                return bytes(out)

    def field(number, value):
        if isinstance(value, int):
            return varint(number << 3) + varint(value)
        return varint(number << 3 | 2) + varint(len(value)) + value

    account = (field(1, b"made-up-google-secret") + field(2, b"GitHub:sample@example.com") + field(3, b"GitHub")
               + field(4, 1) + field(5, 1) + field(6, 2))
    payload = field(1, account) + field(2, 1) + field(3, 2) + field(4, 0)
    return "otpauth-migration://offline?data=" + b64(payload).replace("+", "%2B").replace("/", "%2F").replace("=", "%3D") + "\n"


OUT.mkdir(parents=True, exist_ok=True)
(OUT / "backup-v1.wdauth").write_bytes(backup(RECORDS))
(OUT / "backup-v1-single-website.wdauth").write_bytes(backup(SINGLE_WEBSITE))
(OUT / "transfer-v1.txt").write_text(transfer(), newline="\n")
(OUT / "google-migration.txt").write_text(google(), newline="\n")
print("written to", OUT)
