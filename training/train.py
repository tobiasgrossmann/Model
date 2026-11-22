#!/usr/bin/env python3
"""Unsloth LoRA fine-tuning that resumes from the last checkpoint.

Differences to the previous train.py:
  * loss only on assistant replies (train_on_responses_only), as docs/generator.md assumes
  * every config key is read from training-config.yaml (no silent defaults)
  * validation set (split by conversation, see scripts/split_train_val.mjs)

Usage:
  python train.py
  python train.py --num-epochs 2 --output-dir ./output2
"""
import os

# Must be set before torch / unsloth are imported.
os.environ.setdefault("AMD_SERIALIZE_KERNEL", "3")

import argparse
import logging
import sys
from pathlib import Path

import yaml

# unsloth must be imported before transformers / trl
from unsloth import FastLanguageModel  # noqa: E402
from unsloth.chat_templates import train_on_responses_only  # noqa: E402

from chatml import render_chatml  # noqa: E402
from datasets import load_dataset  # noqa: E402
from transformers.trainer_utils import get_last_checkpoint  # noqa: E402
from trl import SFTConfig, SFTTrainer  # noqa: E402

REQUIRED = [
    "max_seq_length", "num_epochs", "learning_rate", "per_device_train_batch_size",
    "gradient_accumulation_steps", "warmup_steps", "weight_decay", "seed",
    "lr_scheduler_type", "optim", "logging_steps", "eval_steps", "save_steps",
    "save_total_limit", "load_in_4bit", "lora_r", "lora_alpha", "lora_dropout",
    "target_modules", "train_dataset", "val_dataset",
]


def setup_logging(log_file: str) -> logging.Logger:
    fmt = "%(asctime)s %(levelname)s %(message)s"
    handlers = [logging.StreamHandler(sys.stdout), logging.FileHandler(log_file, mode="a")]
    logging.basicConfig(level=logging.INFO, format=fmt, handlers=handlers, force=True)
    return logging.getLogger("train")


def load_config(path: str, log: logging.Logger) -> dict:
    with Path(path).open() as f:
        user_cfg = yaml.safe_load(f) or {}
    cfg = {}
    for k, v in user_cfg.items():  # sections are flattened one level
        if isinstance(v, dict):
            cfg.update(v)
        else:
            cfg[k] = v
    missing = [k for k in REQUIRED if k not in cfg]
    if missing:
        raise KeyError(f"Missing keys in {path}: {missing}")
    tm = cfg["target_modules"]
    if isinstance(tm, str):
        tm = [m.strip() for m in tm.replace(",", " ").split() if m.strip()]
    cfg["target_modules"] = list(tm)
    log.info("Loaded config from %s", path)
    return cfg


def check_model_on_device(model, log: logging.Logger) -> None:
    """Fail early if weights were offloaded (meta device), e.g. because the GPU is too small/busy."""
    import torch

    if torch.cuda.is_available():
        free, total = torch.cuda.mem_get_info()
        log.info("GPU %s: %.1f GiB free of %.1f GiB", torch.cuda.get_device_name(0), free / 2**30, total / 2**30)
    meta = [n for n, p in model.named_parameters() if p.device.type == "meta"]
    if meta:
        raise RuntimeError(
            f"{len(meta)} parameters are on the meta device (e.g. {meta[0]}): the model did not fit "
            "into GPU memory and was offloaded. Free GPU memory (nvidia-smi / rocm-smi, stop other "
            "jobs, close Unsloth Studio) or set load_in_4bit: true in training-config.yaml."
        )


def to_text(dataset, tokenizer):
    # Not tokenizer.apply_chat_template: the Qwen3 template would drop/add think blocks depending on
    # the turn position. chatml.render_chatml matches the app prompt exactly.
    def fmt(row):
        return {"text": render_chatml(row["messages"])}

    return dataset.map(fmt, remove_columns=dataset.column_names)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", default="./training-config.yaml")
    ap.add_argument("--model", default="unsloth/Qwen3-8B")
    ap.add_argument("--train-dataset", default=None, help="overrides data.train_dataset")
    ap.add_argument("--val-dataset", default=None, help="overrides data.val_dataset")
    ap.add_argument("--num-epochs", type=float, default=None, help="overrides training.num_epochs")
    ap.add_argument("--max-seq-length", type=int, default=None, help="overrides training.max_seq_length")
    ap.add_argument("--output-dir", default="./output/")
    ap.add_argument("--log-file", default="training.log")
    args = ap.parse_args()

    log = setup_logging(args.log_file)
    cfg = load_config(args.config, log)
    max_len = args.max_seq_length or cfg["max_seq_length"]
    epochs = args.num_epochs if args.num_epochs is not None else cfg["num_epochs"]
    train_path = args.train_dataset or cfg["train_dataset"]
    val_path = args.val_dataset or cfg["val_dataset"]
    output_dir = str(Path(args.output_dir))
    Path(output_dir).mkdir(parents=True, exist_ok=True)

    log.info("Loading model %s (max_seq_length=%d, 4bit=%s)", args.model, max_len, cfg["load_in_4bit"])
    model, tokenizer = FastLanguageModel.from_pretrained(
        model_name=args.model, max_seq_length=max_len, dtype=None, load_in_4bit=cfg["load_in_4bit"],
    )
    check_model_on_device(model, log)
    model = FastLanguageModel.get_peft_model(
        model,
        r=cfg["lora_r"],
        target_modules=cfg["target_modules"],
        lora_alpha=cfg["lora_alpha"],
        lora_dropout=cfg["lora_dropout"],
        bias="none",
        use_gradient_checkpointing="unsloth",
        random_state=cfg["seed"],
    )

    train_ds = to_text(load_dataset("json", data_files=train_path, split="train"), tokenizer)
    val_ds = to_text(load_dataset("json", data_files=val_path, split="train"), tokenizer)
    log.info("Train rows: %d, validation rows: %d", len(train_ds), len(val_ds))

    trainer = SFTTrainer(
        model=model,
        tokenizer=tokenizer,
        train_dataset=train_ds,
        eval_dataset=val_ds,
        args=SFTConfig(
            output_dir=output_dir,
            dataset_text_field="text",
            max_seq_length=max_len,
            packing=False,
            num_train_epochs=epochs,
            per_device_train_batch_size=cfg["per_device_train_batch_size"],
            per_device_eval_batch_size=1,
            gradient_accumulation_steps=cfg["gradient_accumulation_steps"],
            learning_rate=cfg["learning_rate"],
            warmup_steps=cfg["warmup_steps"],
            weight_decay=cfg["weight_decay"],
            lr_scheduler_type=cfg["lr_scheduler_type"],
            optim=cfg["optim"],
            logging_steps=cfg["logging_steps"],
            eval_strategy="steps",  # older transformers: evaluation_strategy
            eval_steps=cfg["eval_steps"],
            save_strategy="steps",
            save_steps=cfg["save_steps"],
            save_total_limit=cfg["save_total_limit"],
            seed=cfg["seed"],
            bf16=True,
            report_to="none",
        ),
    )

    # Loss only on assistant replies (incl. the empty think block). Tool results are rendered as
    # "user" turns, the 2 system messages come before the first reply: all are masked.
    trainer = train_on_responses_only(
        trainer,
        instruction_part="<|im_start|>user\n",
        response_part="<|im_start|>assistant\n",
    )

    last_ckpt = get_last_checkpoint(output_dir)
    log.info("Resuming from checkpoint: %s" % last_ckpt if last_ckpt else "No checkpoint found, starting fresh")
    trainer.train(resume_from_checkpoint=last_ckpt)

    final_dir = str(Path(output_dir) / "final")
    model.save_pretrained(final_dir)
    tokenizer.save_pretrained(final_dir)
    log.info("Training complete. Final adapter saved to %s", final_dir)


if __name__ == "__main__":
    main()
