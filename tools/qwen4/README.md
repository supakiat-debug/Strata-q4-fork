# tools/qwen4 — everything the Qwen4 fork needs

| file | what it is |
|---|---|
| qwen4-support.patch | the engine patch as `git am`-able mail (base commit 781d7d55, engine 0.1.73) — two patches: the Q4 support, then the UD-Q8_K_XL BF16 name carry |
| add_split_rows.py | appends the 220 split BF16 rows (hc_*_down/inject, ssm_beta/alpha) the fused GGUF pack is missing; edit PACK / SHARDS at the top first |
| add_split_rows_q8.py | the UD-Q8_K_XL variant: the fused HC/SSM rows are Q8_0 in the Q8 GGUF (BF16 in the Q4 one), so it dequantizes them to the same split BF16 rows; edit PACK / SHARDS at the top first |
| expert-profile-qwen4-35b-a3b.bin | ready-made expert-cache profile (STRP v1, 40 layers x 256 experts, all 10,240 pairs ranked; learned from the Q4_K_M routing, valid for the Q8_K_XL quant too). Copy it to `<pack>\expert-profile.bin` — the engine exits at startup when `--expert-profile` names a missing file (no first-run bootstrap) |
| build-q4lite.bat | build recipe: q4_lite geometry, AVX1 ISA floor, CUDA sm_75+sm_86 — repo-relative (builds this repo's engine/); ONE engine serves both UD-Q4_K_M and UD-Q8_K_XL; edit the three machine lines (vcvars, VENV, CUDA) |
| build-vision-cpu.bat | builds strata-vision.exe, the CPU picture reader (AVX1+F16C floor) — repo-relative; the Q8 config's `--vision` block needs it |
| config/strata-qwen4-q8.json | server config for UD-Q8_K_XL: one 12 GB card (gpu 0), port 8080, 131072 context, `--vision` block — start here for Q8 |
| config/strata-qwen4-q8-2060.json | Q8 on the second card (gpu 1), port 8082 — run it ONLY with the first Q8 server closed (each engine page-locks ~52 GiB; 52+52 > 96 GB on the origin box) |
| config/strata-qwen4-q8-split.json | Q8 layer split across both cards: `"gpu": [1,0]` + `"layer_split": "auto"`, port 8083 — the 2026-12-08 win (decode 35.7–48.5 t/s, +59% over single-card Q8) |
| config/strata-qwen4-q4km-3060.json | server config: one 12 GB card (gpu 0), port 8080, 131072 context — start here for Q4 |
| config/strata-qwen4-q4km.json | origin-host dual-GPU config (second card = gpu 1, port 8081); single-GPU machines do not need it |
| examples/run-qwen4-q8.bat | one-click: Qwen4 UD-Q8_K_XL on the main card, port 8080 (origin paths — edit); warns when the vision reader / mmproj / pack are missing |
| examples/run-qwen4-q8-2060.bat | one-click: Q8 on the second card, port 8082, with a port guard that says what squats the port (origin paths — edit) |
| examples/run-qwen4-q8-split.bat | one-click layer split on both cards, port 8083: checks both GPUs are visible, closes :8080, waits for ≥60 GB free RAM first (origin paths — edit) |
| examples/run-q8-2060-cleanbench.bat | the clean-bench ritual for Q8-on-2060: closes :8080 and :8082, waits for RAM, restarts the 2060 server, runs the bench script, reminds you to bring :8080 back |
| examples/run-qwen4-3060.bat | one-click: Qwen4 on the main card, port 8080 (origin paths — edit) |
| examples/run-qwen4-35b.bat | origin dual-GPU example (Qwen4 on the 2060, port 8081) |
| examples/run-qwen4-35b.bat | origin dual-GPU example (Qwen4 on the 2060, port 8081) |

The example bats probe their port first: a stray llama.cpp llama-server (its web page titles itself llama-ui) squatting the port is reported instead of silently losing the page.

Full manual: docs/QWEN4-FORK.md (English + สรุปภาษาไทย).
