# File and transfer formats, version 1

After release, changes may only add to these formats.

All text is UTF-8. Binary values are standard Base64 with padding. Times are milliseconds since 1970 (UTC). IDs are
UUIDs. JSON written by the app has sorted keys. Readers keep record fields they don't know and write them back. A file
with a higher `version`, or an unknown `cipher` or `kdf.name`, is refused with "update the app".

AES-256-GCM values are stored as `nonce (12) || ciphertext || tag (16)`. The "context" below is the additional
authenticated data. No public-key cryptography is used anywhere.

## Record

| Field | Type | Meaning |
| --- | --- | --- |
| `id` | UUID, upper case | Permanent |
| `revision` | integer | Starts at 1, plus 1 on every change |
| `modified`, `created` | ms | |
| `origin` | UUID | Install that made the last change |
| `issuer`, `account`, `note` | text | |
| `websites` | list of text, optional | Bare hosts such as `example.com`, for AutoFill, without repeats. Absent means work it out from `issuer`. Readers ignore a value that isn't a plain host |
| `secret` | Base64 | Raw key bytes |
| `kind` | `totp` or `hotp` | |
| `algorithm` | `SHA1`, `SHA256`, `SHA512` | |
| `digits` | 6 to 8 | |
| `period` | seconds | TOTP |
| `counter` | integer | HOTP |
| `pinned` | bool | |
| `position` | number | Place in the user's order |
| `trashed` | ms, optional | In Trash since. Absent when in the list |
| `purged` | bool | Deleted for good: names, websites and secret are emptied |

Test builds wrote a single address as `website` (text). Readers still take it as a list of one when `websites` is
absent. It is never written.

Any number can appear in a file. Readers must not crash on one: `revision` and `counter` stop at their largest value,
and a record whose `digits` or `period` is out of range is kept but shows no code.

## Merging two copies of one list

For each `id`, keep the record with the higher `revision`, then the later `modified`, then the greater `origin`
(upper case string), then the greater canonical JSON bytes.

Bringing codes in (restore, transfer, import) is different: it never changes or removes a code already in the list.
A record whose `kind`, `algorithm`, `digits`, `period` and `secret` match one in the list is "already here".

## Backup and export file (`.wdauth`)

```json
{"cipher":"AES-256-GCM","created":0,"data":"…","format":"wiredog-authenticator-backup",
 "kdf":{"iterations":3,"memoryBytes":67108864,"name":"argon2id","salt":"…16 bytes…"},"version":1}
```

- Key: Argon2id version 1.3, 1 lane, 32 bytes out, over the password. The password is trimmed of outer whitespace and
  normalized to Unicode NFC.
- Context: `wiredog-authenticator-backup|1|<created>|argon2id|<salt Base64>|<iterations>|<memoryBytes>`
- Plaintext: `{"records":[…]}`, including Trash and deletion records.
- Readers refuse more than 10 MB, 10 iterations or 256 MiB of memory.
- Automatic backup name: `WireDog Auth backup YYYY-MM-DD <first 8 of install ID>.wdauth`. Each install keeps
  its own last 5 and never touches another install's files.

## Device-to-device transfer

1. The new device shows `wdauth-move:1:<Base64 of 32 random bytes>`.
2. Key: HKDF-SHA-256 of those bytes, empty salt, info `wiredog-authenticator-move-1`, 32 bytes out.
3. The old device takes its live records as `{"records":[…]}`, compresses with raw DEFLATE (RFC 1951), and seals with
   context `wdauth-part:1:<code count>`.
4. The result is cut into chunks (420 bytes here; readers accept any size) and shown as a repeating series of QR codes:
   `wdauth-part:1:<code count>:<index from 0>:<number of parts>:<Base64 chunk>`
5. The new device collects every index, joins, opens and adds. Readers refuse more than 200 parts or 5 MB unpacked.

## On-device list (iPhone, iPad and Mac only)

`codes.wdvault` in the app group: `format` `wiredog-authenticator-vault`, `version`, `cipher`, `keys` and `records`.
A random 256-bit vault key encrypts each record on its own, with context
`wiredog-authenticator-vault|1|record|<id>`. `keys` holds the vault key sealed with a Keychain key, context
`wiredog-authenticator-vault|1|key|device`. New ways to unlock are added as new entries in `keys`.

## Test files

`Core/Tests/WAuthCoreTests/Fixtures` is written by `scripts/make_fixtures.py`, which shares no code with the apps.
Every platform must read them.
`backup-v1-single-website.wdauth` holds records in the older `website` form.
