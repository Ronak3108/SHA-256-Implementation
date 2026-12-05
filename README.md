# SHA-256 Implementation: Python & Verilog

Two from-scratch implementations of the **SHA-256** hash function (FIPS 180-4):

| | Language | Purpose |
|---|---|---|
| [`Python/`](Python) | Python 3 (standard library only) | Readable software reference + command-line hashing tool |
| [`Verilog/`](Verilog) | Verilog-2001 | Synthesizable hardware core: message scheduler, compression unit and FSM controller, built as a Vivado project |

The Python version is the golden reference: it is checked against `hashlib` and is what the hardware design is meant to match, step for step.

---

## Table of contents

1. [How SHA-256 works (short version)](#how-sha-256-works-short-version)
2. [Repository layout](#repository-layout)
3. [Python implementation](#python-implementation)
4. [Verilog implementation](#verilog-implementation)
5. [Verification](#verification)
6. [Known limitations](#known-limitations)

---

## How SHA-256 works (short version)

1. **Padding.** Append a `1` bit, then zeros, then the original message length as a 64-bit big-endian integer, so the total length is a multiple of 512 bits.
2. **Blocks.** Split the padded message into 512-bit blocks.
3. **Message schedule.** Expand each block's 16 words `W0..W15` into 64 words:
   `W[i] = σ1(W[i-2]) + W[i-7] + σ0(W[i-15]) + W[i-16]` for `16 ≤ i < 64`.
4. **Compression.** Run 64 rounds on eight working variables `a..h`, using the round constants `K[0..63]` and `W[i]`:
   `T1 = h + Σ1(e) + Ch(e,f,g) + K[i] + W[i]`, `T2 = Σ0(a) + Maj(a,b,c)`.
5. **Chaining.** Add the final `a..h` into the running hash state `H0..H7`. The next block starts from this state.
6. **Digest.** After the last block, `H0..H7` concatenated is the 256-bit digest.

All additions are modulo 2³².

---

## Repository layout

```
SHA-256-Implementation/
├── Python/
│   ├── main.py              # CLI entry point
│   ├── requirements.txt     # (no external dependencies)
│   └── src/
│       ├── __init__.py
│       ├── padding.py       # pad_message(), get_blocks()
│       ├── sha256.py        # sha_256(): expansion + compression + chaining
│       └── utils.py         # rotates, shifts, 32-bit add, bytes <-> words
└── Verilog/
    ├── SHA-256.xpr          # Vivado project
    ├── src/
    │   ├── sha256_pkg.vh            # H0..H7 initial-value `defines
    │   ├── sha256_message_sched.v   # W0..W63 generator
    │   ├── sha256_compression.v     # round function + hash accumulators
    │   ├── sha256_ctrl.v            # FSM controller
    │   └── sha256_top.v             # top level wiring everything together
    └── tb/
        ├── tb_sha256_mess_schdl.v   # message scheduler testbench
        ├── tb_sha256_compression.v  # compression testbench
        └── tb_sha256.v              # full-core testbench (checks "abc")
```

---

## Python implementation

### Requirements

Python 3.9+ and nothing else. It uses only the standard library.

### Usage

Run from inside the `Python/` folder.

```bash
cd Python

# Hash a string
python main.py -s "abc"
# HASH: ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad

# Hash a file
python main.py -f path/to/file.bin
```

### Use it as a library

```python
from src import sha_256

print(sha_256(b"abc"))
# ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
```

### Module overview

| File | Contents |
|---|---|
| `utils.py` | `rotate_right/left`, `shift_right/left`, `bit_add` (mod 2³² sum), `bytes_to_words`, `words_to_bytes` |
| `padding.py` | `pad_message` (SHA-256 padding), `get_blocks` (64-byte chunks) |
| `sha256.py` | `σ0, σ1, Σ0, Σ1, Ch, Maj`, constant tables `H_INIT` and `K`, and `sha_256()` |

### Quick self-check against `hashlib`

```python
import hashlib
from src import sha_256

for n in [0, 1, 55, 56, 63, 64, 65, 119, 1000]:
    m = (bytes(range(256)) * 4)[:n]
    assert sha_256(m) == hashlib.sha256(m).hexdigest(), n
print("all good")
```

The lengths 55, 56, 63, 64 and 65 matter because they sit on the padding boundaries.

---

## Verilog implementation

The hardware is a **one-round-per-clock** iterative core: a 16-word sliding window generates the message schedule on the fly, and a single round unit is reused for all 64 rounds.

### Architecture

```
                 ┌──────────────────────────────────────────────┐
   message[511:0]│                                              │
 ───────────────►│  sha256_message_sched   word_counter ◄───────┼──┐
                 │  (16-word window)       word ────────┐       │  │
                 └──────────────────────────────────────┼───────┘  │ round_cnt
                          ▲ load                        ▼          │
                 ┌────────┴────────┐        ┌──────────────────┐   │
   start ───────►│                 │ init   │ sha256_compression│  │
   next_block ──►│  sha256_ctrl    ├───────►│  a..h, H0..H7     │◄─┘
   is_last_block►│  (FSM)          │ enable │                   ├──► hash[255:0]
                 │                 ├───────►│                   │
   ready ◄───────┤                 │        └──────────────────┘
   digest_ready ◄┤                 │
                 └─────────────────┘
```

### Modules

**`sha256_message_sched`**
Stores the last 16 words in a shift window. On `load`, it captures the 512-bit block as `W0..W15` (big-endian, `W0` = the top 32 bits). For `word_counter < 16` it outputs `W[word_counter]` straight from the window. For `word_counter ≥ 16` it outputs `w_next`, computed combinationally, and shifts it into the window on the clock edge. Because the window holds `W[i-16]..W[i-1]`, the recurrence uses indices 0, 1, 9 and 14.

**`sha256_compression`**
Holds the working variables `a..h` and the hash accumulators `H0..H7`.
- `init` loads `H_INIT` into both `a..h` and `H0..H7` (first block only).
- `enable` performs one round per clock using `K[round]` and `w_in`.
- On round 63 it adds the final state into `H0..H7` and also loads the new `H` into `a..h`, so the next block can start without another `init`.
- `hash_out = {H0, ..., H7}`.

**`sha256_ctrl`**
A six-state FSM. Its outputs are registered and decoded from `next_state`, so they line up with `current_state` and cost no extra cycle.

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> INIT_BLK: start
    INIT_BLK --> LOAD_WORD
    LOAD_WORD --> C_LOOP
    C_LOOP --> C_LOOP: round_cnt != 63
    C_LOOP --> CHECK_BLK: round_cnt == 63
    CHECK_BLK --> LOAD_WORD: next_block
    CHECK_BLK --> DONE: is_last_block
    CHECK_BLK --> CHECK_BLK: waiting
    DONE --> IDLE
```

| State | Does |
|---|---|
| `IDLE` | `ready = 1`, everything else cleared |
| `INIT_BLK` | pulses `init_comp` to load the initial hash values |
| `LOAD_WORD` | pulses `load_word` to capture the message block, `round_cnt = 0` |
| `C_LOOP` | `enable_comp = 1`, `round_cnt` runs 0 → 63 (64 rounds) |
| `CHECK_BLK` | `ready = 1`; waits for `next_block` or finishes if `is_last_block` |
| `DONE` | pulses `digest_valid` for one cycle |

**`sha256_top`** connects the three modules above. `digest_valid` of the controller is exposed as `digest_ready`.

### Top-level ports

| Port | Dir | Description |
|---|---|---|
| `clk` | in | Clock |
| `rstn` | in | Active-low asynchronous reset |
| `start` | in | Pulse for one cycle (while `ready`) to begin a new hash |
| `message[511:0]` | in | Current **already padded** 512-bit block |
| `next_block` | in | One-cycle pulse to process the next block of a multi-block message |
| `is_last_block` | in | High when the current block is the final one |
| `ready` | out | High when the core accepts `start` / `next_block` |
| `digest_ready` | out | One-cycle pulse when `hash` is valid |
| `hash[255:0]` | out | Digest `{H0..H7}`; stays stable until the next `init` |

### Host protocol

**Single-block message** (up to 55 bytes):

1. Drive the padded block on `message` and hold `is_last_block = 1`.
2. Pulse `start` for one cycle.
3. Wait for `digest_ready`, then read `hash`.

**Multi-block message:**

1. Drive block 1 on `message`, set `is_last_block = 0`, pulse `start`.
2. When `ready` goes high again, drive block *n* on `message`, set `is_last_block` to 1 only if it is the last block, and pulse `next_block` for **one** cycle. `next_block` has priority over `is_last_block` in `CHECK_BLK`.
3. Repeat until the last block is done, then wait for `digest_ready`.

A single block takes roughly 70 clock cycles from `start` to `digest_ready`.

### Running the simulation in Vivado

1. Open `Verilog/SHA-256.xpr`.
2. Go to **Settings → Simulation → Simulation top module name** and set it to `tb_sha256` (or right-click `tb_sha256.v` in Sources and choose **Set as Top**).
3. Run **Simulation → Run Behavioral Simulation**. Run for about 1 µs.
4. The Tcl console should print:

```
HASH = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
PASS
```

The other testbenches (`tb_sha256_mess_schdl`, `tb_sha256_compression`) test the scheduler and compression unit in isolation and print `W0..W63` and per-round state, which you can compare against the Python reference.

---

## Verification

- **Python** is checked against `hashlib.sha256` for empty input, single bytes and every padding boundary (55, 56, 63, 64, 65 bytes) plus multi-block inputs.
- **Verilog** is checked with `tb_sha256`, which hashes `"abc"` and compares against the standard test vector above.
- Useful debugging trick: print the intermediate `W[i]` and `a..h` per round from the Python code and diff them with the testbench output to find the first diverging round.

Standard test vectors:

| Input | SHA-256 |
|---|---|
| `""` | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| `"abc"` | `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad` |

---

## Known limitations

- The Verilog core does **not** pad messages. The host or testbench must supply padded 512-bit blocks (`0x80`, zeros, 64-bit length).
- The `comp_done` signal from the compression unit is not used by the controller; the FSM counts rounds itself.
- The core processes one message at a time and has no streaming interface.
- Not hardened against side channels. This is an educational implementation, not a production crypto library.
- The implementation is also "Not Pipelined" so the throughput is less. 

---
