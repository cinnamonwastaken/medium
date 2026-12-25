# How the phone and Medium talk

One port, 47630, TCP and UDP, only in the local network. Nothing goes over a server.

**Pairing.** Medium shows a QR code with `medium://pair?h=<addresses>&p=47630&n=<name>&i=<id>&k=<key>`. The phone's camera app opens it in the
companion app. `k` is a random 32-byte key; it never crosses the network. After the first connection Medium sends a new key inside the encrypted
connection and forgets the one from the picture.

**TCP: commands and lists.** Frames are a 4-byte big-endian length and the content.
1. phone → `{"v":1,"i":<phone id>,"n":<16 random bytes, base64>,"pair":<true with a code just scanned>}`, 2. Medium → `{"v":1,"n":<16 random bytes>}`, both in the clear.
3. From here every frame is AES-256-GCM (ciphertext, then the 16-byte tag). Nonce: 4 zero bytes and the frame's number as 8 bytes, from 0, per direction.
Keys: HKDF-SHA256(key, salt = phone's bytes + Medium's bytes, info = `medium c2s`, `medium s2c`, `medium udp`), 32 bytes each.
The content is JSON with a type `t`. Who does not hold the key cannot produce a first frame that opens, and is cut off.

| phone → Medium | |
|---|---|
| `hello` name | first message |
| `library`, `friends`, `wishes` | asks for the list |
| `achievements` app | one game's |
| `play` id, `stop`, `pause`, `resume`, `install` id | acts like the button in Medium, Medium Mini's rules included |
| `files` id | asks for a game's files, to play it on the phone; on a TCP line of its own |
| `file` n, at, size | a piece of file `n` of that list, 1 MB at most |
| `pad` on | the phone is a controller now, or no longer |

| Medium → phone | |
|---|---|
| `welcome` name, platform, tag, key? | `tag`: 4 bytes that name this connection in UDP; `key`: the new key after pairing |
| `library`, `friends`, `wishes`, `achievements` | the lists |
| `state` running, downloads | whenever it changes |
| `files` exe, args, list | `[path, size]` each, paths inside the game's folder. After that, each `file` is answered in order by a frame that is not JSON: a zero byte, then the content (empty: the file is gone) |
| `rumble` l, r | 0…65535 |
| `note` text | something to tell the user: `signin`, `parents`, `files`, `driver`, `confirm` (the phone has its own words for them) or plain text |

**UDP: the controller.** `01`, tag (4), number (8, big-endian, always rising), AES-GCM of 14 bytes with the `medium udp` key and the same nonce rule:
Windows' XINPUT_GAMEPAD (little-endian: buttons, triggers, sticks), the battery in percent (255 = unknown), one byte 0. Each packet holds the whole
state, so a lost one does no harm; older numbers than the last are dropped. Sent on every change and at least every 100 ms; after 500 ms of silence
all buttons count as let go.

**UDP: finding Medium again** when its address changed: phone broadcasts `02`, 16 random bytes, HMAC-SHA256(key, "find" + bytes) cut to 16.
Medium answers `03` and HMAC-SHA256(key, "here" + bytes) cut to 16.

The Windows edition leaves out `pause` and `resume` (anti-cheat) and sees controllers in games only with the ViGEmBus driver.
