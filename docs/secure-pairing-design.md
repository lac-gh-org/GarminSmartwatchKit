# Secure pairing for the Garmin watch apps (design)

Draft, 2026-12-14.
Nothing here is built.

**Someone with cryptography experience must review this before signed commands are shared with anyone
else:** before the first PR or release that turns them on for other people. Building and testing on one's own
watch can go ahead before. Carbs and overrides aren't harmless: Trio can give insulin on its own (SMBs) for
logged carbs, and a large override raises insulin too. The building blocks are standard. The way they are put
together is new. One choice needs the closest look: only the phone learns whether the code was right
(section 7.1).

Part A is for everyone. Part B is for whoever builds or reviews it.

# Part A: how it works

## 1. Requirements

| Requirement | Here |
|---|---|
| The phone knows which watch app it is talking to, through a key shared at pairing | Pairing gives watch app and phone a shared key. Messages are signed with it, not encrypted |
| Carbs and overrides are protected like boluses, as they can lead to more insulin | Every command is signed. Unsigned ones are always refused, with no switch |
| Pairing uses a code shown on one device and entered on the other | The watch shows 6 digits, the user types them into the phone |
| No pairing again, except after a reinstall or a leaked key | Pair once. Turning commands off keeps the pairing |
| Later: the watch can confirm that the glucose comes from Loop or Trio | Its own PR, with the same pairing (section 5) |

Today the phone checks only the watch's ID and the app's ID, and neither is secret. Garmin doesn't say
whether the link is encrypted. Even if it is, it doesn't show which iPhone app or watch app is talking.

## 2. Pairing

The first time commands are turned on for a watch and its command app. Trio is only the example here:

| | Phone | Watch |
|---|---|---|
| 1 | "Pair Trio WatchAID on Forerunner 970 to send commands." **[Pair]** **[Cancel]** | |
| 2 | "Open Trio WatchAID on Forerunner 970." | "Pair with Trio?" / "Only if you just started this on the phone" |
| 3 | "Type the code from Trio WatchAID on the watch." 6 digits **[Check]** | **482 915** / "Type it in Trio" |
| 4 | "**Paired.** Commands are on." | "Done. Trio shows whether it worked." |
| Wrong code | "**Wrong code. Not paired.** Start again: the watch will show a new code." | "Not paired" |
| Wrong 3 times in a row | The same, and: "If you typed the code correctly, something may be interfering. Try again somewhere else." | "Not paired" |

- Commands are on only after step 4. Cancelled, failed, or not done in 2 minutes: they stay off.
- On the watch, START or a tap on *Pair* means yes, after the screen has been up for half a second
  (`DeliberatePress`). BACK, swipe right, no answer and leaving the app mean no.
- **Names are never fixed in the code.** The phone uses the host app's own name, as the kit already does
  (`hostName`, from the app's display name), and the watch app's and watch's names from its settings. The watch
  shows the host name it got in the invitation and stores it with the key.
- The phone never shows its own code. Typing that one in would make the check worthless.

**Only the phone knows whether the code was right.** It is the side that runs commands, so that is enough. The
watch can't tell, so it never says "Paired" by itself. Someone in the middle could make it accept their key, but
the phone says "Wrong code" and refuses everything from that key. The next successful pairing replaces it.

**Why no camera.** It would need a typed code as a backup anyway, so two ways to build and review, and a QR
code may not fit small screens. It can be added later.

## 3. Paired doesn't mean allowed

Pairing says who is talking. The settings say who may send commands: one app on one watch, as now. Both
are checked for every command.

| Event | Key | Commands |
|---|---|---|
| Commands turned off and on again | Kept | Off, then on, without pairing |
| Another command app or watch chosen | Kept | The old one is refused at once. The new one works, or pairs first |
| App update, restart | Kept | As before |
| Watch removed, plugin deleted, *Forget Pairing* | Deleted on the phone | Off |
| Host app reinstalled, new phone | Gone | Off |
| Only the watch app reinstalled | Gone on the watch | Nothing can be sent until *Pair Again* in the phone's settings |

*Forget Pairing* is for a key that may have leaked, and for a lost or sold watch.

**When the phone no longer knows the watch's key,** for instance after a reinstall, it tells the watch. After
5 s the watch shows "Pair again in Trio's Garmin settings", with the host name it stored, and hides commands.
So the user doesn't wait 30 s for "Not confirmed".

**Turning commands off and on doesn't ask for pairing again.** While they are off, everything is refused, also
with a right key. Pairing each time would mostly teach people to tap through it.

**Glucose never depends on pairing.** It is shown as today, whatever happens here.

## 4. What it stops, and what not

| Stopped | Not stopped |
|---|---|
| Someone nearby who makes up, changes or repeats a command | Someone holding the unlocked watch or phone |
| Another iPhone app that sends commands or fakes answers | Someone who blocks messages. The watch then says "Not confirmed" |
| Another watch app, also one with the same ID, if the user didn't pair it | Someone listening: messages are signed, not hidden |
| Someone in the middle during pairing: 1 chance in 1,000,000 per try | Someone in the middle who makes the watch accept their key during a failed pairing. Until the next successful one, they could fake answers on the watch. The phone says "Wrong code" and refuses their commands |

## 5. Signed glucose, later

Its own PR after commands work. Commands don't wait for it. The phone then signs the glucose with the key
that is already there, so nobody pairs again. Pairing is then also offered when the watch app is set up,
and can be skipped.

Open until that PR: what a paired watch shows when a reading isn't signed. The suggestion is to show it, marked
"Not verified". Hiding it could hide a real low.

That PR should also look at the case above: someone in the middle makes the watch accept their key, and then
their glucose would look verified. For commands that ends with the next successful pairing, which is needed anyway.
Pairing only for glucose may never be repeated. A confirmation on the watch could be added then.

The first version only has to leave room: kind `84` is reserved, and the phone ignores flags it doesn't
know in "asks" (section 8). Otherwise it would refuse newer watch apps.

## 6. What was left out, to keep it small

| Left out | Why that's fine |
|---|---|
| QR code | Section 2 |
| A waiting time after wrong codes | Each try needs a new tap and gives one blind guess in a million. A wait would mostly punish typing mistakes. The warning after 3 stays |
| A "pairing ended" message | The phone sends the list with commands off before it deletes the key |
| Support for unsigned or older commands | The kit's main branch accepts no commands yet, so nothing breaks |
| Face ID or the passcode when commands are turned on | Loop and Trio don't ask for it with the Apple Watch either (dev branches, 2026-12-14) |

# Part B: for building and review

## 7. Pairing in detail

### 7.1 Standards

| Step | Standard | Phone (CryptoKit) | Watch (`Toybox.Cryptography`) |
|---|---|---|---|
| Key pairs, one use only | P-256: NIST SP 800-186 | `P256.KeyAgreement.PrivateKey()` | `KeyPair`, `KEY_PAIR_ELLIPTIC_CURVE_SECP256R1` |
| Shared secret | ECDH: NIST SP 800-56A Rev. 3 | `sharedSecretFromKeyAgreement` | `KeyAgreement`, `KEY_AGREEMENT_ECDH` |
| Code | Numeric Comparison: Bluetooth Core 5.4, Vol 2 Part H, 7.2.1 | `HMAC`, `SHA256` | `HashBasedMessageAuthenticationCode`, `Hash` |
| Proof of the same key | Authentication stage 2: the same, 7.3 | `HMAC` | HMAC |
| Keys from the secret | HKDF-SHA-256: RFC 5869 | `HKDF<SHA256>` | HMAC, two steps |
| Signatures | HMAC-SHA-256: RFC 2104 | `HMAC<SHA256>` | HMAC |
| Random numbers | The system's own | `SecRandomCopyBytes` | `randomBytes` |

Different from Bluetooth, for the reviewer:

- The phone compares the codes, not the user. The watch can't learn the result, and accepts the key once
  `MACp` is right (section 2). **Please look at this one closely.**
- Full-length HMAC and 32-byte nonces. Both coordinates of the public keys, the app's ID, the host's ID, the
  try's ID and the method are covered.
- HKDF with one label per purpose instead of f2 and f3.

**Why not just a 6-digit password?** Anyone who recorded the messages could try all million codes in an instant.
Here the code is the result of the key exchange, so seeing it helps nobody.

### 7.2 Messages

P is the phone, W the watch, `sid` a random ID for this try.

| | Direction | Kind | Contents after format and kind (1 byte each) | When |
|---|---|---|---|---|
| Invite | P → W | `8F` | Host ID (16), name length (1), name | The pairing screen is open |
| Ready | W → P | `10` | Nothing | *Pair* was chosen on "Pair with Trio?" |
| M1 | P → W | `90` | Host ID (16), `sid` (16), method (1: always 2), name length (1, at most 32), name, `PKp` (65) | |
| M2 | W → P | `11` | `sid`, `PKw` (65), commitment `C` (32) | |
| M3 | P → W | `91` | `sid`, nonce `Np` (32) | After M2 |
| M4 | W → P | `12` | `sid`, nonce `Nw` (32) | After M3. The watch shows its code |
| M5 | P → W | `92` | `sid`, `MACp` (32) | `C` fits and the typed code is right |
| M6 | W → P | `13` | `sid`, `MACw` (32) | `MACp` is right |
| Cancel | Both | `9F`, `1F` | `sid` | |

After M6 the watch stores the key and sends a first signed message. With it the phone is paired, and only then
drops an older key for this watch and app. The watch drops its older key when it stores the new one.

**Rules the code's strength depends on:**

1. The watch sends `C` before it gets `Np`, and `Nw` only after. Otherwise an attacker can search for a match.
2. **One exchange for each tap, on both sides. Neither restarts by itself.** Otherwise an attacker can repeat
   it until the codes happen to match.
3. A wrong code ends the try. The next has new keys and nonces.
4. The watch stores a key only after a right `MACp`, and never says that pairing worked. The phone does.

A small simulation of the steps with a 3-digit code gave about 1 in 1,000 with these rules, as expected.
Without rule 1 the attacker always got through, and without rule 2 in 1,292 of 2,000 runs.

**Cancel if:** a public key isn't on the curve or is the side's own, a check fails, a length is wrong, or a
message comes out of order or twice with other contents. Ignore other `sid`s and exact copies. The name may hold
only letters, spaces, `-` and `.`, so nobody can show digits of their own on the watch. The phone leaves anything
else out of the name it sends, and sends "phone" if nothing is left.

### 7.3 Computation

`||` means joined together. Text in quotes is ASCII without a closing zero. `hello` is the body of M1.

```
TH0  = SHA-256("GarminSmartwatchKit/2 keys" || hello || app ID (16) || PKw (65))
C    = HMAC(key Nw, "GarminSmartwatchKit/2 commit" || TH0)
TH   = SHA-256("GarminSmartwatchKit/2 transcript" || TH0 || Np || Nw)
code = first 4 bytes of SHA-256("GarminSmartwatchKit/2 code" || TH),
       as an unsigned big-endian number, modulo 1,000,000, always 6 digits

Z    = ECDH shared secret: the x coordinate, 32 bytes, big-endian
PRK  = HKDF-Extract(salt = Np || Nw, Z)
key  = HKDF-Expand(PRK, "GarminSmartwatchKit/2 " || purpose || TH, 32 bytes)
       purpose: "confirm phone", "confirm watch", "watch to phone", "phone to watch", "key id"
key ID = first 8 bytes of the "key id" key; not secret

MACp = HMAC("confirm phone" key, TH)
MACw = HMAC("confirm watch" key, TH)
```

Afterwards only the two message keys and the key ID are kept.

**Garmin's byte order:** its documentation wants keys in little-endian order, each coordinate by itself,
without the leading `04`. CryptoKit uses big-endian. For the shared secret the order isn't documented, so
the test vectors decide. `getBytes()` can return null. Then pairing fails.

### 7.4 Where the keys are

- **Phone:** the host app's keychain, `AfterFirstUnlockThisDeviceOnly`, not synchronized. One entry for each
  watch and watch app. Commands also arrive while the phone is locked, and the key shouldn't move to a new
  phone with a backup.
- **Watch:** `Application.Storage`, one pairing, the newest host.
- The host ID is 16 random bytes, made when the plugin is added. `rawState` holds it and the key IDs, never keys.
  Keychain entries can outlive a deleted app, so the plugin deletes its own entries that `rawState` doesn't know.
- If the keychain can't be read, commands are refused and nothing is deleted.
- No keys in logs or issue reports.

## 8. Signed messages

```
{ "v": 2, "req": "signed", "b": <body, base64>, "m": <HMAC-SHA-256 of the body, base64> }
{ "v": 2, "req": "pair",   "b": <body, base64> }
```

The bytes that are signed are the bytes that are sent, and the receiver reads only those. So it doesn't matter how
Swift and Monkey C write dictionaries. Numbers are big-endian and unsigned. `text` is its length (2 bytes),
then UTF-8.

Every signed body starts with: format (1, always 2), kind (1), host ID (16), key ID (8), counter (8, from 1).

| Kind | From | What follows |
|---|---|---|
| `01` command | Watch | Request ID (16), confirmed at (8, ms since 1970), command code (1), parameter (length 2, then bytes) |
| `02` asks | Watch | Flags (1): `1` wants the preset list. `2` and `4` are for signed glucose. Unknown flags are ignored |
| `81` answer | Phone | Request ID (16), result code (1), message (text) |
| `82` presets | Phone | Commands on (1), most carbs in g (4), number of overrides (1), each: running (1), name (text); the same for temp targets. Commands off: 0 and empty everywhere |
| `84` | Phone | Reserved for signed glucose |

| Command code | Parameter |
|---|---|
| 1 carbs | Whole grams (4) |
| 2 start override, 4 start temp target | The preset's name, the same bytes as in the list |
| 3 stop override, 5 stop temp target | Empty |
| 6 bolus, 7 meal bolus | Reserved for part 5, refused until then |

Result codes 1 to 6: `carbs_logged`, `override_started`, `override_stopped`, `temp_target_started`,
`temp_target_stopped`, `success`. `80` to `82` (hex): `failure`, `partial_failure`, `in_progress`.

A body is refused if it is too short, has anything left over, isn't valid UTF-8, or has an unknown kind or
code. Each direction has its own key, so a message can't be sent back to its sender.

**The phone checks, in this order:**

1. The watch is one of the chosen ones. Shape and size are right.
2. The host ID is ours, there is a key for this watch **and** app, and the signature is right. Until here nothing is changed.
3. The counter is higher than the last one. It is saved **before** the command goes on, in one step. If it
   isn't higher, nothing runs: the phone repeats the stored answer or says that the command came twice.
4. Everything checked today: insulin refused, 30 s, request ID, switch, command app and watch.
5. **New: the command was confirmed after commands were last turned on or moved.** Otherwise one held back
   while they were switched off and on again could still run, as the key now stays.
6. Permission again right before the host is called.

A resend must be the same bytes. The counter also closes a gap of today: repeated carbs could run again if
the host restarts within the 30 s.

**The "pair again" notice.** If check 2 fails, also because of another host ID (a reinstalled host has a new one),
the phone answers
`{ "v": 2, "req": "notice", "host": <host ID>, "key": <key ID> }`. It can't be signed, as there may be no key, so
anyone could fake it. The watch therefore takes it only as a hint: it says to pair again and hides commands
until the next signed list. It waits 5 s first and ignores the notice if a signed answer comes: with Trio and
Loop on one phone, the one that isn't paired also sends a notice. It deletes no key, and doesn't claim that nothing was done. The phone sends at most
one in 10 s.

The watch takes only preset lists with a higher counter than the last, and only the answer it waits for.

**Traps:** in Monkey C a `Number` is 32 bits and signed, so counter, times and the code need `Long`. Compare
signatures over their whole length; in Swift with `HMAC.isValidAuthenticationCode`.

## 9. Other apps

- Older watch apps, watchfaces and datafields get glucose as today. Version 1 commands are refused with
  "Update the watch app to send commands. Nothing was done."
- Complication and WatchControls can't send commands until they support this: pairing screens, signed
  commands, checked answers. Their author can be offered the Monkey C code from Trio WatchAID and Loop WatchAID, under a
  licence that fits. Their repositories have no licence, so nothing is copied from them.

## 10. PRs

| | What |
|---|---|
| First | A small test app on a real watch: Garmin's crypto against the vectors, byte order, time, background |
| – | Building PRs 1 and 2, and testing on one's own watch, with the test vectors and the simulated attacker test |
| – | **A review by someone with cryptography experience, before PR 1 or 2 is merged into a shared branch or released** |
| 1 | Kit: pairing and signing, together with 4b. Main never accepts an unsigned command |
| 2 | Trio WatchAID and Loop WatchAID: the same on the watch |
| 3 | Later: signed glucose, before boluses (part 5) |

The kit's maintainer decides whether 1 is split, and whether the key storage should use LoopKit's `KeychainManager`. Its default lets
the key move to a new phone, so it would need its own setting.

The description of PR 1 points to this design, says who reviewed it and what came of it, and asks for comments
on the one unusual choice in 7.1: only the phone learns whether the code was right.

## 11. Tests

- **Signatures:** any bit changed, the other direction's key, a key from another watch, app or host: refused.
- **Format:** bodies cut off at every length, one extra byte, unknown kinds and codes: refused.
- **Replay:** the same command twice, also after a relaunch; a lower counter; 31 s old: refused.
- **Pairing:** a wrong code ends the try; *No*, BACK, leaving and a timeout store nothing; commands stay off.
- **Warning:** shown after 3 wrong codes in a row, and the count starts again after a right one.
- **Notice:** comes for a missing key, another host ID, a wrong key ID and a wrong signature. With two hosts on
  one phone, a signed answer from the right one wins. A fake one deletes nothing on the
  watch, and the next signed list brings the commands back.
- **Simulated attacker in the middle:** the code is wrong whichever side they finish first. If they send the
  watch a right `MACp`, the watch takes their key, but the phone refuses everything from it, and the next
  successful pairing replaces it.
- **Paired doesn't mean allowed:** several apps on several watches, over every combination of settings. Commands run
  from exactly one, or none. Every row of the table in section 3.
- **Glucose** goes out unchanged when never paired, during pairing, after a failure and with a locked keychain.
- **On the watch:** a five-button and a touch-first watch; reinstall and update; phone locked; Trio and Loop on one
  phone.

## 12. Test vectors

Both the Swift and the Monkey C tests must produce exactly these. The key pairs and `Z` are from RFC
5903, section 8.1, so they are public: **never use them outside tests.** The values were computed
with Java 21 and Perl, and the message signatures checked with OpenSSL. `Z` matches the RFC, and the same HKDF
code gives RFC 5869's first test case. They have not been run in Swift or Monkey C.

Input:

```
app ID   fbab5ed8-4aa6-4f53-8fb5-732660aa2e34  (Trio WatchAID)
host ID  101112131415161718191a1b1c1d1e1f
sid      202122232425262728292a2b2c2d2e2f
name     Trio
Np       303132333435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f
Nw       505152535455565758595a5b5c5d5e5f606162636465666768696a6b6c6d6e6f

phone's private key
         c88f01f510d9ac3f70a292daa2316de544e9aab8afe84049c62a9c57862d1433
PKp      04
         dad0b65394221cf9b051e1feca5787d098dfe637fc90b9ef945d0c3772581180
         5271a0461cdb8252d61f1c456fa3e59ab1f45b33accf5f58389e0577b8990bb3
watch's private key
         c6ef9c5d78ae012a011164acb397ce2088685d8f06bf9be0b283ab46476bee53
PKw      04
         d12dfb5289c8d4f81208b70270398c342296970a0bccb74c736fc7554494bf63
         56fbf3ca366cc23e8157854c13c58d6aac23f046ada30f8353e74f33039872ab

hello    0290 101112131415161718191a1b1c1d1e1f 202122232425262728292a2b2c2d2e2f
         02 04 5472696f, then PKp
```

Result:

```
Z        d6840f6b42f6edafd13116e0e12565202fef8e9ece7dce03812464d04b9442de
PRK      150caccb325dc42cd002720117046565314a033bc0270e3b0bb560abda0a67ef

TH0      826067fe4be027199cdb66afc65c11a069690382ea43376f4a3be0a8f9d9a061
C        6c8ab864fc9f138f15249281cd2d0424a767c5321a6f862732673ae95b6c1de9
TH       d18240547605445f1c237e1e8917f12fce9bd7d08e159f92cf1e9c0585eff6d0
code     630809   (from 1316630809)
keys
  confirm phone   8d6f095f9e904e09d8a31f5b86aa92205db009e465b8745b439a4f8b3b723e10
  confirm watch   ec34e1a0531d0f72425dc7f712496f110c85e7be07ef79d9aaffbf8eadfa25ad
  watch to phone  416e1d48f52f8a67d4ee7f17265f6613d33fdbc43885e9ddb9f4fb12e607c827
  phone to watch  49b1e3c212ef7b78dfabec719807c72833602c0a0e904dc0e77e3b2b551cd84d
key ID   6422aefd1ec73253
MACp     561370aad325cffca13601e51da1b3577c814052f37b441159af82e752acac28
MACw     6415f5289e3ad59977080891a57f831aaa0956cff478cd9da716e1d55fcef3a3
```

A code that needs its leading zeros and is above 2^31, where a signed 32-bit number goes wrong:

```
Np       0000091d3435363738393a3b3c3d3e3f404142434445464748494a4b4c4d4e4f
TH       b5ec699ecc0cf235b4b359058463334b78fed80d1f589165f06b765a9b3e8f5f
code     000503   (from 2522000503)
```

Messages, with these keys. Request ID `7b0f6d52-3c1e-4a8b-9d2f-5e6a7b8c9d0e`, confirmed
at 1797249600000. The body first, its signature on the last line:

```
asks, with all three flags set, counter 1
  0202101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000000000001
  07
  m 79ce7fca957ef005961dc6c1e1756228e0fce8c455249bb924fb3edb80ad3ac2

45 g carbs, counter 2
  0201101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000000000002
  7b0f6d523c1e4a8b9d2f5e6a7b8c9d0e000001a2746c8a000100040000002d
  m f084258bf48655f68eaeb890fc82364c9ad231f5fe8c5844033028612759306d

start override "Übung 🚴", counter 4294967297 (more than 32 bits)
  0201101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000100000001
  7b0f6d523c1e4a8b9d2f5e6a7b8c9d0e000001a2746c8a0002000bc39c62756e6720f09f9ab4
  m 956562b30fb2deccfbdd212cfe8cffd34f843409694f96cc49a84e66fe86e5ed

answer "Carbs logged.", counter 1
  0281101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000000000001
  7b0f6d523c1e4a8b9d2f5e6a7b8c9d0e01000d4361726273206c6f676765642e
  m c1b2a44efce98a2f5798c6bc741366411a388d56f3c60f1864b8ccffa95aa463

presets, counter 2: commands on, 250 g, overrides "Exercise" and "Übung 🚴" (running), no temp targets
  0282101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000000000002
  01000000fa02000008457865726369736501000bc39c62756e6720f09f9ab400
  m 442adb4c34f77cfb32554b262c99d419da335c3fa2cc66fb769743d5b07c9589

commands off, counter 3
  0282101112131415161718191a1b1c1d1e1f6422aefd1ec732530000000000000003
  00000000000000
  m c26eb2d9bff93691b2621058ed124e1e2066fb5d3abc706be158c5793d2e3bb3
```

## 13. Checked and assumed

**Checked:** the phone's code (1434dc7) and the watch's (c533694). The Bluetooth sections in the original. Garmin's
crypto is documented for all 20 watches, and an app that uses it compiles for all 20, also in the background and
glance. The vectors, as said above.

**Assumed, to be tested:** Garmin's crypto gives right results quickly enough, refuses points that aren't on
the curve, and `randomBytes` is random enough. Deleting a watch app clears its storage, updating keeps it. The
watch's clock is within 30 s of the phone's. The contents of the NIST documents and RFCs, and how the keychain behaves
after a reinstall and in backups, are from general knowledge.
