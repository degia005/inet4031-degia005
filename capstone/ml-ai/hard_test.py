#!/usr/bin/env python3
"""Test both models on 20 titles I wrote with wording the generator never uses.

Labels follow the same rules as the generator (see ARCHITECTURE.md).
Usage: python3 hard_test.py --data data/hard-test.csv --models models
"""
import argparse
import csv
import os

import joblib

TARGETS = ("category", "severity")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="data/hard-test.csv")
    parser.add_argument("--models", default="models")
    args = parser.parse_args()

    with open(args.data, newline="", encoding="utf-8") as f:
        rows = list(csv.DictReader(f))
    models = {t: joblib.load(os.path.join(args.models, f"{t}.joblib")) for t in TARGETS}

    right = {t: 0 for t in TARGETS}
    misses = []
    print(f"Hard test set: {len(rows)} hand-written titles with wording the generator never uses\n")
    for row in rows:
        line = []
        for t in TARGETS:
            probs = models[t].predict_proba([row["title"]])[0]
            best = int(probs.argmax())
            guess = str(models[t].classes_[best])
            conf = float(probs[best])
            ok = guess == row[t]
            right[t] += ok
            line.append(f"{t} {guess} ({conf:.2f}){'' if ok else ' WRONG, expected ' + row[t]}")
            if not ok:
                misses.append((row["title"], t, guess, row[t], conf))
        print(f"- {row['title']}\n    " + " | ".join(line))

    print()
    for t in TARGETS:
        print(f"{t} accuracy on the hard set: {right[t]}/{len(rows)} = {right[t] / len(rows):.2f}")
    print(f"\n{len(misses)} wrong suggestion(s):")
    for title, t, guess, expected, conf in misses:
        print(f"  {title!r}: {t} said {guess} ({conf:.2f}), expected {expected}")


if __name__ == "__main__":
    main()
