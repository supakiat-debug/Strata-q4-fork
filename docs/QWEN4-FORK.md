# Qwen4-35B-A3B (Unsloth UD-Q4_K_M) on Strata 0.1.73 — fork manual

## Why this fork exists
Official Strata builds of the 0.1.73 era ship with an **AVX2 CPU floor**: they refuse to start on older server CPUs. This fork's origin machine is a dual Xeon E5-2697 v2 (Ivy Bridge-EP — AVX1 only, no AVX2/FMA/F16C), so the engine is built from source with `-DSTRATA_ISA_FLOOR=avx`, plus three small engine fixes the Qwen4-Exp GGUF needs. Upstream merged its own Qwen4/q4_lite support one day after our base commit (see Upstream below) — this fork deliberately **stays on the proven 0.1.73 line**: the point is a tree that is known to chat on old hardware, not tracking upstream.

## What was changed (5 files, +108/-7 vs upstream 781d7d55 — two patches)
1. `engine/include/strata/artifact/gguf_reader.hpp` — reads `nextn_predict_layers` and subtracts the draft block from the trunk (the UD GGUF counts the nextn block inside `block_count` and in every per-layer array; the engine has no qwen4exp MTP path, so the draft block's entries stay unread — mirrors the existing hy_v4_flash guard). `attention.compress_ratios` is validated against all blocks, draft included.
2. `engine/include/strata/core/family_layout.hpp` — the same nextn drop on the metadata-to-geometry path.
3. `engine/src/core/native_dense.cpp` — the fused-split fix (this is the file CUDA/Windows builds compile; the sycl/ copy is the SYCL twin): `attn_qkv_gate` is registered as one fused buffer, and `blk.N.attn_qkv.weight` / `blk.N.attn_gate.weight` are registered as WeightRef **views** of it (row_bytes = ne0/32*34; the gate view starts at row_bytes*8192) — zero extra VRAM. (2026-12-07: the #4741 BF16->Q8_0 path now carries the tensor name — UD-Q8_K_XL keeps the GDN dense in BF16, and an unnamed pending item never matched the split pattern, so every GDN layer died at init with 'blk.0.attn_qkv.weight is missing' until this one line.)
4. `engine/sycl/src/core/native_dense.cpp` — same registration for SYCL builds (Pending keeps the tensor name).
5. `terminal/tools/strata_tokenizer.py` — pre-tokenizer label `qwen4` maps to the `qwen35` rule: the BPE is byte-identical (248,320 tokens / 247,587 merges, sha256-verified against the pack). Without this, `iq_pack.py` aborts with UnknownPreTokenizer.

Ready-made: `tools/qwen4/qwen4-support.patch` — apply to a clean 0.1.73 tree with `git am tools/qwen4/qwen4-support.patch` (two patches in one mailbox: the Q4 support, then the Q8 BF16 name carry).

## Proven on (origin host, 2026-12-05/06)
- dual Xeon E5-2697 v2 (24C/48T, AVX1), 96 GB, 2 NUMA; ASUS ROG RTX 3060 12 GB + RTX 2060 12 GB; Windows 11; CUDA 13.0
- chatted at ~3-4 tok/s on the 2060 with `--spec 4` (MTP drafter on)
- 131,072-token context: ready in 36 s, 1,057 MiB VRAM free with everything loaded, expert cache auto-shrank 3,236 → 2,641 slots to fit the KV
- no rope/YaRN work needed for 128k: GGUF metadata `qwen4exp.context_length` = 1,048,576 (trained); `--max-context` is runtime-only

## Measured performance (2026-12-06)

Origin host: dual Xeon E5-2697 v2 (AVX1), 96 GB, **ASUS ROG RTX 3060 12 GB** (device 0), Windows 11, CUDA 13.0. Fork build8 (`-DSTRATA_GEOMETRY=q4_lite -DSTRATA_ISA_FLOOR=avx`), context 131,072, KV int8, `--spec 4 --spec-min-p 0.5`. Conditions: shared load (the DSH chat ran on the same single slot), one bench pass per quant — trend numbers, not idle-machine peaks. Both quants packed with the same pipeline (iq_pack `--compat-bf16` → add_split_rows 220 rows → cut the layer-40 line of `native_experts.txt`); the bundled `expert-profile-qwen4-35b-a3b.bin` is valid for both.

| metric | UD-Q4_K_M | UD-Q8_K_XL |
|---|---|---|
| prefill @ ~810 tok | 454–721 t/s | 418–438 t/s |
| prefill @ ~2.8K tok | 774–851 t/s | 621–625 t/s |
| prefill @ ~10.9K tok | 924 t/s | 669–762 t/s |
| prefill @ ~43.3K tok | 948 t/s | 702–723 t/s |
| TTFT @ ~43.3K tok | ~46 s | ~60–62 s |
| decode @ 2.8K ctx | 54.4 t/s | 28.0 t/s |
| decode @ 10.9K ctx | 58.1 t/s | 29.4 t/s |
| decode @ 43.3K ctx | 56.5 t/s | 30.5 t/s |
| expert cache (auto) | 2,633 slots / 4.81 GiB | 665 slots / 2.07 GiB |
| decode cache hit rate | 79–87% | 54–60% |
| VRAM free after load | 1,055 MiB | 1,039 MiB |
| max temp / power | 82°C / 144 W | 77°C / 122 W |

Reading:
- **Q8 needs no engine rebuild**: `q4_lite` is the model-shape family, not a quant name, and the engine already carries Q8_0 expert kernels. Its dense.bin is larger (3.47 vs 0.78 GiB) because attn/hc stay BF16 in the UD-Q8_K_XL GGUF.
- **Decode is ~1.9x slower than Q4**, more than the ~1.73x expert-byte ratio: the BF16 dense block eats the VRAM the expert cache would use (665 vs 2,633 slots), dropping hit rate to 54–60% and pushing ~6–9% of expert reads over PCIe (Q4: 3–5.7%).
- **Quality is a wash** on the four bench samples (math riddle, merge_intervals, Thai liquid-cooling summary, 27-ball divisibility): both correct. A rare Chinese-character artifact in Thai text (数据中心 / 热点 / 移 / 来的) appears in **both** quants — suspected qwen4→q35 pre-tokenizer patch or the model itself, not the quant.
- Rule of thumb on this host: **Q4_K_M = speed mode (54–58 t/s), Q8_K_XL = quality mode (28–30 t/s)**.

## Build (tools/qwen4/build-q4lite.bat)
Prerequisites: Visual Studio Build Tools (vcvars64), CUDA Toolkit with nvcc, and a venv with `cmake` + `ninja` (`pip install cmake ninja`). SRC and BLD now default to the repo itself (`<repo>\engine` -> `<repo>\build-q4lite`) — edit only the three machine lines (vcvars path, VENV, CUDA paths), or point BLD at your own build dir to reuse one — then run it. ONE engine serves both UD-Q4_K_M and UD-Q8_K_XL: q4_lite is the model shape, not a quant name. Flags that matter:
- `-DSTRATA_GEOMETRY=q4_lite` — the Qwen4-Exp geometry (n_embd 2048, 40 trunk layers, hc 4, 256 experts / 8 used, ssm_conv_channels 8192, ssm_value_dim 4096; QSA layers on blk%4==3, GDN on the rest)
- `-DSTRATA_ISA_FLOOR=avx` — the whole point on old Xeons; on a modern CPU you may drop it (or set avx2)
- `-DSTRATA_ENABLE_CUDA=ON -DCMAKE_CUDA_ARCHITECTURES=75;86` — Turing (2060) + Ampere (3060); set your own archs, or CUDA off for CPU-only

## Pack the model (once per machine)
1. Get the Unsloth **Qwen4-35B-A3B UD-Q4_K_M** GGUF — two shards (`-00001-of-00002`, `-00002-of-00002`) in one folder.
2. `python terminal\tools\iq_pack.py --gguf <shard1.gguf> --out <pack-dir> --compat-bf16` — sibling shard auto-detected; expect `788 tensors, 344 served natively` and 84 compat-bf16 tensors.
3. `python tools\qwen4\add_split_rows.py` (edit `PACK`/`SHARDS` at the top first): appends 220 split BF16 kind-4 rows — hc_mlp_down/inject + hc_attn_down/inject x40x2 and ssm_beta/ssm_alpha x30 — to `dense.bin` and extends `index.txt`. Why: the GGUF stores these pairs **fused** (hc_*_down_inject, attn_qkv_gate, ssm_beta_alpha) while the engine asks for the canonical split names — the failure without this is `blk.0.hc_attn_inject.weight is missing`. For **UD-Q8_K_XL** use `tools\qwen4\add_split_rows_q8.py` instead: the fused HC/SSM rows are Q8_0 in the Q8 GGUF (BF16 in the Q4 one), so that variant dequantizes them to the same split rows — everything else in this section is identical.
4. Trim the draft layer from `native_experts.txt`: delete the line for the nextn/draft block (line 40 in this pack). The engine drops the draft block from the trunk (patches 1-2), so a listed draft layer makes the loader demand tensors that are never registered.
5. Put the expert profile in place: copy the repo's ready-made `tools\qwen4\expert-profile-qwen4-35b-a3b.bin` to `<pack-dir>\expert-profile.bin`. The engine does **not** create it on a first run — with `--expert-profile` pointing at a missing file it exits 1 at startup (verified on the Q8 pack, 2026-12-06). To start cold instead, drop the `--expert-profile` flag; `--expert-profile-save` then writes the learned ranking at QUIT. **Never delete the profile once it exists.**

Re-pack recipe (new GGUF): truncate `dense.bin` to 473,206,272 bytes, restore `index.txt` from `index.txt.pre-split.bak`, re-run step 3, redo step 4.

## Run
```
python terminal\serve\server.py --engine strata --config tools\qwen4\config\strata-qwen4-q4km-3060.json --port 8080
```

For UD-Q8_K_XL: `--config tools\qwen4\config\strata-qwen4-q8.json` — same shape, Q8 pack paths, plus a `--vision` block for the CPU picture reader (build it with `tools\qwen4\build-vision-cpu.bat`; `tools\qwen4\examples\run-qwen4-q8.bat` runs it end to end).
Config notes (templates in `tools/qwen4/config/`, paths must be edited to your machine):
- `gpu` = the nvidia-smi index (server.py forces `CUDA_DEVICE_ORDER=PCI_BUS_ID`). Single-GPU machine: 0.
- `--max-context 131072` + `--kv int8` = 128k profile on a 12 GB card. Halve to 65536 if another engine shares the card.
- `--spec 4 --spec-min-p 0.5` = the MTP/spec decode — a big decode win; never trade it away for VRAM (measured: removing it cost 36% decode).
- `--expert-profile` and `--expert-profile-save` both point at the pack's `expert-profile.bin` — the repo ships a ready-made one for this model (`tools\qwen4\expert-profile-qwen4-35b-a3b.bin`: STRP v1, 40 layers x 256 experts, all 10,240 pairs ranked; learned from the Q4_K_M routing and valid for the Q8_K_XL quant of the same model).
- `--conversation-cache-mib 1024 --conversation-cache-slots 2` keeps two warm chats resident.
- Log warning `... lendable slots (100%) will read their experts from the pack ... prompts can read ~3x slower` = RAM too tight for the expert lend region (seen when a second 30 GB engine was resident). Run Qwen4 alone or free RAM.

## Clients / DSH
server.py answers **any** `model` name in chat requests — point OpenAI-compatible clients (and DSH providers) at `http://127.0.0.1:<port>/v1` unchanged; for DSH set `contextWindow: 131072` on the provider. The origin host runs a 3-mode start.bat: (1) the 3060's Qwen3.8 backend alone, (2) Qwen4 alone on the 3060 :8080 (DSH works unchanged), (3) Qwen3.8 first, then the 2060 is switched on and Qwen4 128k comes up on :8081 — that dual-card ritual (second card disabled while the first engine page-locks its pinned arena, PnPUT switches) is an origin-host quirk; single-GPU machines skip all of it.

## Cautions
- never delete `expert-profile.bin`; never drop `--spec`/MTP to save VRAM
- 128k + a second engine on the same GPU → the lend-slot slowdown above
- a llama.cpp llama-server from earlier tests can squat port 8081 - its page titles itself **llama-ui**, Strata's own page titles **Strata**; the example bats now probe the port and say which one answers before starting
- packs: the split rows are appended **at the end** of dense.bin — the old index backup (`index.txt.pre-split.bak`) is the re-pack anchor

## Upstream
- base: `781d7d55abe30e99eb9394a8601f68536cf99f6c` (engine 0.1.73, 2026-12-03) of https://github.com/Niko1221/Strata — MIT, see LICENSE
- upstream merged its own Qwen4/q4_lite support the next morning (2026-12-04: `34973822be` q4lite reader/loader, `5ddb280956` geometry checks + qwen4 pre-tokenizer, `ac82c26777` Terminal/Control wiring, PR 7774) — those builds keep the modern ISA floor. If you want the 0.2.x line, rebase these 5 patches onto it; this fork stays on 0.1.73 because that is what is proven on AVX1 silicon.
- the fork history is **shallow** (single-commit graft). To push it to your own GitHub: `git fetch --unshallow origin` first (needs the full upstream history, ~160 MB), then `git push -u origin fork-main`.

## สรุปภาษาไทย
- **fork นี้คืออะไร**: Strata 0.1.73 (MIT, ฐาน 781d7d55) + แพตช์ 5 ไฟล์ ให้ Qwen4-35B-A3B (UD-Q4_K_M) คุยได้จริงบน CPU **AVX1 เท่านั้น** (Xeon E5 v1/v2) ที่บิลต์ทางการไม่รองรับ (AVX2 gate) — build ด้วย `-DSTRATA_ISA_FLOOR=avx` และ geometry `q4_lite`
- **แพตช์**: ตัด draft block (nextn 41→40) ออกจาก trunk / ลงทะเบียน attn_qkv+attn_gate เป็น view บน buffer ฟิวส์ attn_qkv_gate (ไม่เปลือง VRAM) + สคริปต์ add_split_rows.py เติมแถว BF16 แยก 220 แถวลง pack / pre-tokenizer `qwen4` = กฎ `qwen35` (BPE เหมือนกันเป๊ะ) + carrying ชื่อ tensor ผ่าน path BF16→Q8_0 (แก้ GDN init fail ของ UD-Q8_K_XL)
- **128k = ค่า runtime** `--max-context 131072` ไม่ต้อง recompile (GGUF ฝึกมา 1,048,576) — ทดสอบบน 2060 พร้อมใน 36 วิ VRAM เหลือ 1,057 MiB เกลี่ย expert cache เองเหลือ 2,641 slots คุยได้ ~3-4 tok/s
- **benchmark (2026-12-06, ASUS ROG RTX 3060 12 GB + Xeon E5-2697 v2, 128k, shared load)**: Q4_K_M decode 54–58 t/s / prefill ~950 t/s; Q8_K_XL decode 28–30 t/s / prefill ~700–760 t/s — คุณภาพเท่ากัน (artifact จีนปนไทยพบทั้งสอง quant ไม่ใช่เรื่อง quant) Q8 ช้ากว่าที่คาดจาก bytes เพราะ dense BF16 กิน VRAM → expert cache เหลือ 665 slots (hit 54–60% vs 79–87%) — สรุป: Q4 = โหมดเร็ว, Q8 = โหมดคุณภาพ — ตารางเต็ม: ส่วน Measured performance ด้านบน
- **pack**: `iq_pack.py --gguf <shard1> --out <dir> --compat-bf16` → `add_split_rows.py` (UD-Q8_K_XL: `add_split_rows_q8.py` — แถวฟิวส์ในไฟล์ Q8 เป็น Q8_0 สคริปต์ dequant เป็นแถว BF16แยกเหมือนเดิม) → ตัดบรรทัด draft layer ออกจาก `native_experts.txt` → copy `tools\qwen4\expert-profile-qwen4-35b-a3b.bin` ไปวางเป็น `<pack>\expert-profile.bin` (engine ไม่ได้สร้างให้รันครั้งแรก — ไฟล์ขาด = exit 1 ทันที) / ห้ามลบ profile / ห้ามถอด `--spec`
- เครื่องอื่น: แก้ path ใน config; build-q4lite.bat ชี้ที่ engine ของ repo เองแล้ว (แก้แค่ vcvars/VENV/CUDA) — build ครั้งเดียวได้ exe ที่รันได้ทั้งสอง quant ตั้ง gpu ตาม nvidia-smi (เครื่องการ์ดเดียว = 0) แล้ว `server.py --engine strata --config ... --port 8080` — client ทุกตัวชี้แบบ OpenAI-compatible ได้เลย (server ไม่สนชื่อโมเดล)
- ฝั่ง upstream รวม q4lite/qwen4 ทางการเช้าวันที่ 12-04 (สาย 0.2.26 ซึ่งยัง gate AVX2) — fork นี้จึงยึด 0.1.73 ที่พิสูจน์แล้วบน AVX1 ไว้ตามเดิม
