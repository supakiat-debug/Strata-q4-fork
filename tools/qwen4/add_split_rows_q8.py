# add_split_rows.py - split fused Q8_0 rows to canonical HC / SSM-gate BF16 rows for the Qwen4-Exp pack (UD-Q8_K_XL variant - paths edited; Q4 original: add_split_rows.py).
import numpy as np, pathlib, struct, os
PACK = pathlib.Path(r"C:\Llama\Strata-data\packs\qwen4-35b-a3b-ud-q8_k_xl")
SHARDS = [pathlib.Path(r"C:\Llama\Strata-data\models\Qwen4-35B-A3B-UD-Q8_K_XL-00001-of-00002.gguf"),
          pathlib.Path(r"C:\Llama\Strata-data\models\Qwen4-35B-A3B-UD-Q8_K_XL-00002-of-00002.gguf")]
NL, Q8_0 = 40, 8
def rstr(f):
    n = struct.unpack("<Q", f.read(8))[0]
    return f.read(n)
def skip_value(f, t):
    fixed = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8, 13: 2, 14: 2, 15: 16}
    if t in fixed:
        f.read(fixed[t])
    elif t == 8:
        rstr(f)
    elif t == 9:
        et = struct.unpack("<I", f.read(4))[0]
        for _ in range(struct.unpack("<Q", f.read(8))[0]):
            skip_value(f, et)
    elif t == 16:
        for _ in range(struct.unpack("<Q", f.read(8))[0]):
            rstr(f)
    else:
        raise ValueError("kv type %d" % t)
def read_dir(path):
    with open(path, "rb") as f:
        assert f.read(4) == b"GGUF", "not GGUF: " + str(path)
        f.read(4)
        n_tensors = struct.unpack("<Q", f.read(8))[0]
        n_kv = struct.unpack("<Q", f.read(8))[0]
        align = 32
        for _ in range(n_kv):
            key = rstr(f).decode()
            t = struct.unpack("<I", f.read(4))[0]
            if key == "general.alignment" and t == 4:
                align = struct.unpack("<I", f.read(4))[0]
            elif key == "general.alignment" and t == 5:
                align = struct.unpack("<Q", f.read(8))[0]
            else:
                skip_value(f, t)
        out = {}
        for _ in range(n_tensors):
            name = rstr(f).decode()
            nd = struct.unpack("<I", f.read(4))[0]
            dims = [struct.unpack("<Q", f.read(8))[0] for _ in range(nd)]
            dt = struct.unpack("<I", f.read(4))[0]
            off = struct.unpack("<Q", f.read(8))[0]
            out[name] = (off, dims, dt)
        end = f.tell()
        return out, (end + align - 1) // align * align
dirs = []
for p in SHARDS:
    d, ds = read_dir(p)
    dirs.append((p, ds, d))
    print(p.name, len(d), "tensors, data_start", ds)
def raw_bytes(name):
    for p, ds, d in dirs:
        if name in d:
            off, dims, dt = d[name]
            with open(p, "rb") as f:
                f.seek(ds + off)
                ne0, ne1 = dims[0], dims[1]
                return f.read(ne0 * ne1 // 32 * 34), dims, dt
    raise KeyError(name)
plan = []
for L in range(NL):
    for c, fu, a, b in [("blk.%d.hc_attn_down.weight", "blk.%d.hc_attn_down_inject.weight", 0, 256),
                        ("blk.%d.hc_attn_inject.weight", "blk.%d.hc_attn_down_inject.weight", 256, 4),
                        ("blk.%d.hc_ffn_down.weight", "blk.%d.hc_ffn_down_inject.weight", 0, 256),
                        ("blk.%d.hc_ffn_inject.weight", "blk.%d.hc_ffn_down_inject.weight", 256, 4)]:
        plan.append((c % L, fu % L, a, b))
for L in range(NL):
    fu = "blk.%d.ssm_beta_alpha.weight" % L
    if any(fu in d for _, _, d in dirs):
        plan.append(("blk.%d.ssm_beta.weight" % L, fu, 0, 32))
        plan.append(("blk.%d.ssm_alpha.weight" % L, fu, 32, 32))
idx_path = PACK / "index.txt"
lines = idx_path.read_text().splitlines()
head = [l for l in lines if l.startswith("#")]
rows = [l for l in lines if not l.startswith("#")]
have = set(r.split(" ", 1)[0] for r in rows)
dense = PACK / "dense.bin"
size0 = dense.stat().st_size
assert size0 % 64 == 0
print("dense.bin", size0, "B; index rows", len(rows))
def q8_dequant(raw):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 34)
    d = b[:, :2].copy().view(np.float16).astype(np.float32)
    q = b[:, 2:].view(np.int8).astype(np.float32)
    return (d[:, :, None] * q[:, None, :]).reshape(-1)
def to_bf16(v):
    assert np.isfinite(v).all(), "non-finite weight"
    u = np.ascontiguousarray(v, dtype=np.float32).view(np.uint32)
    r = ((u >> 16) & np.uint32(1)) + np.uint32(0x7FFF)
    return ((u + r) >> np.uint32(16)).astype("<u2").tobytes()
new_rows, written = [], 0
with open(dense, "r+b") as f:
    f.seek(size0)
    for i, (canon, fused, a, b) in enumerate(plan):
        assert canon not in have, "already in index: " + canon
        raw, dims, dt = raw_bytes(fused)
        assert dt == Q8_0, "%s type %d" % (fused, dt)
        ne0, nf = dims[0], dims[1]
        assert (nf == 260 and b in (256, 4)) or (nf == 64 and b == 32), "%s ne1 %d" % (fused, nf)
        vals = q8_dequant(raw)
        blob = to_bf16(vals[a * ne0:(a + b) * ne0])
        assert len(blob) == ne0 * b * 2
        off = size0 + written
        f.write(blob)
        written += len(blob)
        new_rows.append("%s 0 4 %d %d %d %d %d %d 0 0 1 0 0 0 0 0 0 0" % (canon, off, len(blob), off, len(blob), ne0, b))
        if i % 40 == 0:
            print("  %3d/%d %s" % (i, len(plan), canon))
    f.flush()
    os.fsync(f.fileno())
print("appended %d B (%.1f MiB)" % (written, written / 1048576))
bak = idx_path.with_suffix(".txt.pre-split.bak")
if not bak.exists():
    bak.write_text(idx_path.read_text())
new_pool = size0 + written
out = [head[0], "# align 64 pool %d tensors %d" % (new_pool, len(rows) + len(new_rows))] + rows + new_rows
tmp = idx_path.with_suffix(".txt.new")
tmp.write_text("\n".join(out) + "\n")
os.replace(tmp, idx_path)
print("index.txt rows", len(rows) + len(new_rows), "pool", new_pool)
have = set(r.split(" ", 1)[0] for r in out[2:])
allg = set(n for _, _, d in dirs for n in d)
bad = []
for L in range(NL):
    p = "blk.%d." % L
    for n in [p+"hc_attn_norm.weight", p+"hc_attn_down.weight", p+"hc_attn_up.weight", p+"hc_attn_inject.weight",
              p+"hc_ffn_norm.weight", p+"hc_ffn_down.weight", p+"hc_ffn_up.weight", p+"hc_ffn_inject.weight",
              p+"ffn_gate_inp.weight", p+"ffn_gate_inp_shexp.weight", p+"ffn_gate_shexp.weight",
              p+"ffn_up_shexp.weight", p+"ffn_down_shexp.weight"]:
        if n not in have:
            bad.append(n)
    if p + "ssm_beta_alpha.weight" in allg:
        for n in [p+"ssm_out.weight", p+"ssm_alpha.weight", p+"ssm_beta.weight", p+"ssm_conv1d.weight",
                  p+"ssm_norm.weight", p+"ssm_dt.bias", p+"ssm_a"]:
            if n not in have:
                bad.append(n)
        if p + "attn_qkv_gate.weight" not in allg:
            bad.append(p + "attn_qkv_gate(fused)")
    else:
        for n in [p+"attn_q.weight", p+"attn_k.weight", p+"attn_v.weight", p+"attn_output.weight",
                  p+"attn_q_norm.weight", p+"attn_k_norm.weight", p+"indexer.q_proj.weight", p+"indexer.k_proj.weight"]:
            if n not in have:
                bad.append(n)
for n in ["output.weight", "output_norm.weight", "output_hc_norm.weight", "output_hc_down.weight",
          "output_hc_up.weight", "token_embd.weight"]:
    if n not in have:
        bad.append(n)
print("MISSING:" if bad else "coverage OK - every needed name is served")
for n in bad:
    print("  " + n)
