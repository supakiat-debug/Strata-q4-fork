# Strata — Qwen4 fork (AVX1 / older CPUs)

Fork of [Niko1221/Strata](https://github.com/Niko1221/Strata) (MIT) at engine **0.1.73** (upstream commit `781d7d55`, 2026-12-03), adding **Qwen4-35B-A3B (Unsloth UD-Q4_K_M)** support that runs on **AVX1-only CPUs** — the machines the official AVX2-floored builds refuse to start on.

Proven on: dual Xeon E5-2697 v2 (AVX1, no AVX2), 96 GB, **ASUS ROG RTX 3060 12 GB** (also a RTX 2060 12 GB), Windows 11 — chatting at ~3-4 tok/s on a 2060, 131,072-token context, 36 s to ready.

Measured on the ASUS ROG RTX 3060 12 GB (2026-12-06, 128k context, shared load): **UD-Q4_K_M** decodes at 54–58 tok/s, prefills ~950 tok/s; **UD-Q8_K_XL** decodes at 28–30 tok/s, prefills ~700–760 tok/s — equal quality, Q4 = speed mode, Q8 = quality mode. Numbers: [docs/QWEN4-FORK.md](docs/QWEN4-FORK.md).

- Manual (English + สรุปภาษาไทย): [docs/QWEN4-FORK.md](docs/QWEN4-FORK.md)
- Tooling, patch, configs, examples: [tools/qwen4/](tools/qwen4/README.md)
- Apply to a stock 0.1.73 tree: `git am tools/qwen4/qwen4-support.patch`

Story in three commits: upstream base → `Qwen4-35B-A3B UD-Q4_K_M: nextn trunk drop, fused GDN/HC split views, qwen4 pre-tokenizer` → fork tooling & docs. The history is shallow; `git fetch --unshallow origin` before pushing it to your own GitHub.
