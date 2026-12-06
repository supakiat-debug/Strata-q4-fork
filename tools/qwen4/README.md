# tools/qwen4 — everything the Qwen4 fork needs

| file | what it is |
|---|---|
| qwen4-support.patch | the 5-file engine patch as `git am`-able mail (base commit 781d7d55, engine 0.1.73) |
| add_split_rows.py | appends the 220 split BF16 rows (hc_*_down/inject, ssm_beta/alpha) the fused GGUF pack is missing; edit PACK / SHARDS at the top first |
| expert-profile-qwen4-35b-a3b.bin | ready-made expert-cache profile (STRP v1, 40 layers x 256 experts, all 10,240 pairs ranked; learned from the Q4_K_M routing, valid for the Q8_K_XL quant too). Copy it to `<pack>\expert-profile.bin` — the engine exits at startup when `--expert-profile` names a missing file (no first-run bootstrap) |
| build-q4lite.bat | build recipe: q4_lite geometry, AVX1 ISA floor, CUDA sm_75+sm_86; edit the 5 set-lines (vcvars, VENV, SRC, BLD, CUDA) |
| config/strata-qwen4-q4km-3060.json | server config: one 12 GB card (gpu 0), port 8080, 131072 context — start here |
| config/strata-qwen4-q4km.json | origin-host dual-GPU config (second card = gpu 1, port 8081); single-GPU machines do not need it |
| examples/run-qwen4-3060.bat | one-click: Qwen4 on the main card, port 8080 (origin paths — edit) |
| examples/run-qwen4-35b.bat | origin dual-GPU example (Qwen4 on the 2060, port 8081) |

Both example bats probe their port first: a stray llama.cpp llama-server (its web page titles itself llama-ui) squatting the port is reported instead of silently losing the page.

Full manual: docs/QWEN4-FORK.md (English + สรุปภาษาไทย).
