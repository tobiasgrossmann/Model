#!/usr/bin/env python3
"""Merge the LoRA adapter into the 16-bit base model and export GGUF.

Steps:
  1. Load the 16-bit base (NOT the 4-bit one) and merge the adapter into it.
  2. Save the merged HF model to ./merged-16bit
  3. Clone/build llama.cpp (once), convert to GGUF (f16) and quantize.

Differences to the previous export_gguf.py:
  * merged model / f16 GGUF / quantized files are rebuilt automatically when the adapter is
    newer (or with --force); the old script silently reused stale files from a previous run
  * does NOT install llama.cpp's requirements-convert_hf_to_gguf.txt (it pins a CPU torch and
    would replace the ROCm torch of the training environment); only `gguf` and `sentencepiece`
    are installed if missing
  * checks that the adapter belongs to the base model and prints the output sizes

Usage:
  /home/tobi/.unsloth/studio/unsloth_studio/bin/python export_gguf.py
  ... export_gguf.py --adapter output/checkpoint-1500 --name qwen2.5-7b-health-ck1500
  ... export_gguf.py --quant q4_k_m --quant q5_k_m --force
Needs: git, cmake, a C++ compiler (sudo apt install git cmake build-essential)
"""
import argparse
import importlib.util
import json
import subprocess
import sys
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("--base", default="unsloth/Qwen2.5-7B-Instruct")
ap.add_argument("--adapter", default="output/final")
ap.add_argument("--merged-dir", default="merged-16bit")
ap.add_argument("--out-dir", default="gguf")
ap.add_argument("--llama-cpp", default="llama.cpp")
ap.add_argument("--name", default="qwen2.5-7b-health")
ap.add_argument("--quant", action="append", default=None,
                help="quant type(s), repeatable. default: q8_0 and q4_k_m")
ap.add_argument("--force", action="store_true", help="rebuild merged model and all GGUF files")
args = ap.parse_args()
quants = args.quant or ["q8_0", "q4_k_m"]

adapter = Path(args.adapter)
adapter_file = adapter / "adapter_model.safetensors"
if not adapter_file.exists():
    sys.exit(f"Adapter not found: {adapter_file}")


def run(cmd, **kw):
    print("+", " ".join(map(str, cmd)), flush=True)
    subprocess.run(cmd, check=True, **kw)


def is_stale(target: Path) -> bool:
    """True if target is missing, older than the adapter, or --force was given."""
    return args.force or not target.exists() or target.stat().st_mtime < adapter_file.stat().st_mtime


# ---- 1. merge into the 16-bit base ------------------------------------------
merged = Path(args.merged_dir)
if is_stale(merged / "config.json"):
    import torch
    from peft import PeftModel
    from transformers import AutoModelForCausalLM, AutoTokenizer

    adapter_base = json.loads((adapter / "adapter_config.json").read_text()).get("base_model_name_or_path", "")
    if adapter_base and adapter_base.split("/")[-1].replace("-bnb-4bit", "") != args.base.split("/")[-1]:
        print(f"WARNING: adapter was trained on {adapter_base}, merging into {args.base}")

    print("Loading 16-bit base:", args.base)
    base = AutoModelForCausalLM.from_pretrained(args.base, torch_dtype=torch.bfloat16, device_map="cpu")
    model = PeftModel.from_pretrained(base, adapter)
    model = model.merge_and_unload()
    model.save_pretrained(merged, safe_serialization=True)
    # tokenizer comes from the adapter dir so the chat template matches training
    AutoTokenizer.from_pretrained(adapter).save_pretrained(merged)
    del model, base
    print("Merged model saved to", merged)
    args.force = True  # everything downstream must be rebuilt
else:
    print("Reusing existing", merged, "(adapter unchanged)")

# ---- 2. llama.cpp --------------------------------------------------------------
lc = Path(args.llama_cpp)
if not lc.exists():
    run(["git", "clone", "--depth", "1", "https://github.com/ggml-org/llama.cpp", str(lc)])
quantize = lc / "build" / "bin" / "llama-quantize"
if not quantize.exists():
    run(["cmake", "-B", "build", "-DGGML_CUDA=OFF"], cwd=lc)  # quantize is CPU-only
    run(["cmake", "--build", "build", "--target", "llama-quantize", "-j"], cwd=lc)

# Converter dependencies: torch/transformers/numpy/safetensors already exist in the training env.
missing = [m for m in ("gguf", "sentencepiece") if importlib.util.find_spec(m) is None]
if missing:
    run([sys.executable, "-m", "pip", "install", "-q", *missing])

# ---- 3. convert + quantize --------------------------------------------------------
out = Path(args.out_dir)
out.mkdir(exist_ok=True)
f16 = out / f"{args.name}-f16.gguf"
if args.force or not f16.exists():
    run([sys.executable, str(lc / "convert_hf_to_gguf.py"), str(merged),
         "--outfile", str(f16), "--outtype", "f16"])
for q in quants:
    dst = out / f"{args.name}-{q}.gguf"
    if args.force or not dst.exists():
        run([str(quantize), str(f16), str(dst), q.upper()])

print("\nDone:")
for p in sorted(out.glob(f"{args.name}-*.gguf")):
    print(f"  {p}  {p.stat().st_size / 1e9:.1f} GB")
