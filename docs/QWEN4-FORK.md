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

## Measured performance (2026-12-08) — Q8 on the 2060, and the 3060+2060 layer split

Same origin host, same fork build8, same packed Q8 pack, methodology identical to the 2026-12-06 round (shared load, one pass per test — trend numbers).

### Q8_K_XL on the RTX 2060 12 GB (`config/strata-qwen4-q8-2060.json`, :8082)

The first attempt ran with the 3060 Q8 server (:8080) still up — catastrophic: each Q8 engine page-locks ~52 GiB of host RAM for its expert complement, and **52 + 52 > 96 GB — the two Q8 servers must never run at the same time on this box**. With both up, the 2060 engine saw only 7.9 GiB commit left, pinned 3.06 GiB of experts, kept 0 of 166 lendable prompt slots' experts in RAM, and read every prompt chunk from SSD: tg 3.8–4.2 t/s, pagefile 8.7 GB. The clean ritual (`examples/run-q8-2060-cleanbench.bat`: close :8080 → wait for RAM → restart :8082 → bench) gave 87.4 GiB available and a 431 MB pagefile:

| metric | bad run (both servers) | clean run (:8080 closed) | speedup |
|---|---|---|---|
| tg @2.8K / 10.9K | 4.2 / 3.8 t/s | 25.4 / 26.9 t/s | 6.0x / 7.1x |
| pp asymptote | 61–129 t/s | ~620 t/s | ~5x |
| TTFT @43K | 336 s | ~70 s | 4.8x |

Clean-run numbers: decode **25.4 / 26.9 / 26.4 t/s** @ 2.8K / 10.9K / 43.3K (flat — no depth decay), prefill asymptote **~620 t/s**, decode hit rate **57.6%** (117,605/204,200 lookups, +7.0% read over PCIe — healthy, same band as the 3060 Q8), GPU util avg 94.2%, temp max 72 °C, power max 130.9 W, VRAM constant 10,373 MiB. All four quality probes correct (one minor CJK slip in the Thai summary — the known artifact class). 2060 Q8 ≈ **0.85–0.9x** of 3060 Q8 (consistent with the ~0.83x card ratio seen on Q4) and ≈ **half** of 2060 Q4 (expected: Q8 moves 2x the bytes per weight and its expert cache is ~4x smaller, 669 vs 2,630 slots).

### Q8_K_XL layer split across 3060+2060 (`config/strata-qwen4-q8-split.json`, :8083) — the split WINS

`"gpu": [1, 0]` + `"layer_split": "auto"` → the engine chose **K=21** from free VRAM (layers 0–20 = CUDA0/3060, layers 21–39 + output head + draft = CUDA1/2060, one hand-off per window). Note the auto orderer put the *faster* card FIRST — the slower 2060 ended up as Main; Phase B should pin K explicitly (`"layer_split": "26"`-style) to give the 3060 more layers.

Phase A startup checklist, answered:
1. **The Windows/WDDM pin cap is real but not fatal**: `multi-GPU under WDDM: at most 8 GiB of the expert arena is pinned (STRATA_ARENA_PIN_GIB changes it)` — of the 31.88 GiB expert arena only **7 GiB (10 slices)** got pinned; the rest is resident large pages *without* a lock. The strong form "8 GiB cap → SSD-bound → Q8 split dead" is **disproven** by the numbers below.
2. **5.3x the expert cache**: 1,819 slots (5.66 GiB) on CUDA0 + 1,710 (5.32 GiB) on CUDA1 = **3,529 slots / 10.98 GiB** vs 665–669 on a single card. The engine entered mid-coverage mode (#4870): 3,529 of 10,240 profiled slots (34.5%), adaptive defaults every 4→2, swaps 96→192, decay 0.70→0.92; the prompt path borrows 166 slots per card.
3. PCIe probe 11.7 / 10.8 GB/s → pcie_frac settled at 0.25–0.30.
4. No refusal; one real warning — `Windows commit: 19.7 GiB left of a 106.3 GiB limit` (tight but stable through ~2 h incl. 79K-token prompts). server.py auto-added a 17 GiB conversation cache even though the config dropped the flags — fine, all bench prompts were unique-seed.

Bench results:

| test | prompt_n | pp t/s | tg t/s | TTFT s | hit rate |
|---|---|---|---|---|---|
| pp-target-512 | 810 | 193.9 / 292.8 | 9.7 / 30.8 | 4.2 / 2.8 | 61.5% / 89.4% |
| pp-target-2048 | 2803 | 563.3 / 558.7 | 42.4 / 39.9 | 5.0 / 5.0 | 91.4% / 91.5% |
| pp-target-8192 | 10937 | 814.2 | 42.2 | 13.4 | 92.7% |
| pp-target-32768 | 43308 | **912.9** | 29.7 | **47.4** | 91.5% |
| tg-depth-2048 | 2811 | 505.0 | **35.7** | 5.6 | 89.4% |
| tg-depth-8192 | 10945 | 844.9 | **43.0** | 13.0 | 94.4% |
| tg-depth-32768 | 43316 | 929.7 | **48.5** | 46.6 | **95.6%** |

- **The split wins on both prefill and decode against every single-card Q8 run on this box**: pp ~913 t/s @43K (vs ~700–760 on the 3060 alone), tg **35.7 / 43.0 / 48.5 t/s** @ 2.8K / 10.9K / 43.3K (vs 28.0 / 29.4 / 30.5) — up to **+59% decode**, and tg now *rises* with context depth instead of flat/decaying: decode hit rate 84–96% (vs 54–60% single-card) because the 5.3x bigger VRAM cache keeps the whole working set resident even at 43K. TTFT @43K: 47.4 s vs 69.8 s on the 2060 alone (−32%).
- Post-bench long-context tests (browser): 52K prompt (83% reused) tg 35.0 @89.7% hit; 69.9K prompt tg 32.9 @86.5%; **79.1K fresh prompt: pp 521.1 t/s, tg 34.4 t/s, hit 90.0%** — the split handles ~80K context stably; deep conversations (76–79K) decode 25–34 t/s, still above single-card Q8-3060 at 43K.
- All 4 quality probes correct (same known mixed-language slip class as single-card runs — model quirk, not split-induced).
- Cross-engine summary on this box (all Q8_K_XL / Q4_K_M, same filler corpus):

| engine | GPUs | pp asymptote | tg @2.8K/10.9K/43.3K | decode hit | expert cache |
|---|---|---|---|---|---|
| Q4_K_M | 3060 | ~950 | 54.4 / 58.1 / 56.5 | 79–87% | 2,633 slots / 4.81 GiB |
| Q8_K_XL | 3060 | ~700–760 | 28.0 / 29.4 / 30.5 | 54–60% | 665 / 2.07 GiB |
| Q4_K_M | 2060 | ~690 | 45.0 / 51.3 / 52.3 | 90–92% | 2,630 / 5.76 GiB |
| Q8_K_XL | 2060 | ~620 | 25.4 / 26.9 / 26.4 | 57.6% | 669 |
| **Q8_K_XL split** | **3060+2060** | **~913** | **35.7 / 43.0 / 48.5** | **84–96%** | **3,529 / 10.98 GiB** |

- The win mechanism is **capacity + overlap, not raw FLOPS**: two 12 GB cards contribute 10.98 GiB of expert cache (vs 2.07), and each card computes its own stage's layers while the other works the next window.
- Hardware stayed healthy: both cards near-full but with 1.0–1.2 GiB headroom (10,585 / 10,115 MiB used), temps ≤68 °C; power confirms both cards computed (2060 avg 90 W / max 121 W, 3060 avg 78 W / max 92 W). `utilization.gpu` read 0% at 5 s sampling — WDDM + bursty kernels defeat the sampler; **power is the reliable signal here**.

Caveats / Phase B next (in order): thin Windows commit headroom (19.7 GiB left at startup — never start another Q8-class server next to this one; raise the page file first if a 0xC0000409 crash appears); the slower 2060 currently holds the head/draft stage (auto orderer) → try explicit `"layer_split": "26"` (or 24/28) with `"gpu": [1,0]`; sweep `--pipeline-windows` / `--batch-groups` and re-add the conversation-cache flags (split+cache coexistence is now proven); `STRATA_ARENA_PIN_GIB` 8→16 GiB experiment (WDDM may refuse — that's the data point). Remember the ~24 GiB unpinned arena portion reads through pageable memory on misses: a cold-cache burst (new domain, first long prompt) is slower than the hit-rate numbers suggest (first pp-target-512 rep: 193.9 t/s, 61.5% hit).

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

For UD-Q8_K_XL: `--config tools\qwen4\config\strata-qwen4-q8.json` — same shape, Q8 pack paths, plus a `--vision` block for the CPU picture reader (build it with `tools\qwen4\build-vision-cpu.bat`; `tools\qwen4\examples\run-qwen4-q8.bat` runs it end to end). Two more Q8 shapes from the 2026-12-08 round: `strata-qwen4-q8-2060.json` (Q8 on the second card, gpu 1, port 8082 — only with the first Q8 server closed, see the RAM rule above) and `strata-qwen4-q8-split.json` (layer split across both cards, `"gpu": [1,0]` + `"layer_split": "auto"`, port 8083; `examples/run-qwen4-q8-split.bat` guards both cards + free RAM before starting).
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
- **ผลทดสอบ 2026-12-08 (2060 เดี่ยว + layer split)**: (1) Q8 บน 2060 เดี่ยว (ปิด :8080 ก่อนเสมอ — Q8 แต่ละตัว page-lock ~52 GiB, 52+52 > 96 GB ห้ามรันคู่กัน): decode 25.4/26.9/26.4 t/s คงที่ถึง 43K, prefill ~620, hit 57.6% ถ้ารันคู่ :8080 จะตกเป็น 3.8–4.2 t/s (อ่าน SSD ทุก chunk) — (2) **Q8 layer split 3060+2060 ชนะทุกการรัน single-card**: engine เลือก K=21 เอง, expert cache รวม 3,529 slots / 10.98 GiB (5.3 เท่าของการ์ดเดียว), prefill ~913 t/s @43K, decode **35.7 / 43.0 / 48.5 t/s** @2.8K/10.9K/43.3K (+59% เทียบ 3060 เดี่ยว) และ tg *สูงขึ้น* ตามความลึกเพราะ hit rate 84–96%, TTFT @43K 47 วิ (−32% เทียบ 2060 เดี่ยว), รองรับ ~80K context คงที่ — กลไกที่ชนะคือ capacity + overlap ไม่ใช่ FLOPS; cap pin 8 GiB ของ WDDM ของจริงแต่ไม่ร้ายแรง (pin แค่ 7 GiB จาก arena 31.88 GiB ก็ยังชนะ) — รายละเอียด/ตารางเต็ม + ขั้นตอน Phase B: ส่วน Measured performance (2026-12-08) ด้านบน
- **pack**: `iq_pack.py --gguf <shard1> --out <dir> --compat-bf16` → `add_split_rows.py` (UD-Q8_K_XL: `add_split_rows_q8.py` — แถวฟิวส์ในไฟล์ Q8 เป็น Q8_0 สคริปต์ dequant เป็นแถว BF16แยกเหมือนเดิม) → ตัดบรรทัด draft layer ออกจาก `native_experts.txt` → copy `tools\qwen4\expert-profile-qwen4-35b-a3b.bin` ไปวางเป็น `<pack>\expert-profile.bin` (engine ไม่ได้สร้างให้รันครั้งแรก — ไฟล์ขาด = exit 1 ทันที) / ห้ามลบ profile / ห้ามถอด `--spec`
- เครื่องอื่น: แก้ path ใน config; build-q4lite.bat ชี้ที่ engine ของ repo เองแล้ว (แก้แค่ vcvars/VENV/CUDA) — build ครั้งเดียวได้ exe ที่รันได้ทั้งสอง quant ตั้ง gpu ตาม nvidia-smi (เครื่องการ์ดเดียว = 0) แล้ว `server.py --engine strata --config ... --port 8080` — client ทุกตัวชี้แบบ OpenAI-compatible ได้เลย (server ไม่สนชื่อโมเดล)
- ฝั่ง upstream รวม q4lite/qwen4 ทางการเช้าวันที่ 12-04 (สาย 0.2.26 ซึ่งยัง gate AVX2) — fork นี้จึงยึด 0.1.73 ที่พิสูจน์แล้วบน AVX1 ไว้ตามเดิม
