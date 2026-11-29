#!/usr/bin/env python3
"""Compute the CVSS v3.1 base score of a vector string.

Usage:
  python3 cvss.py "CVSS:3.1/AV:N/AC:L/PR:L/UI:R/S:C/C:L/I:L/A:N" [--score 5.4]

Prints "<score> <severity>", for example "5.4 Medium".
Exit status: 0 = valid vector (and --score matches when given),
1 = --score differs from the computed score, 2 = invalid vector or usage.

The formulas, weights and Roundup function follow the FIRST CVSS v3.1
specification (sections 5, 6 and 7, and Appendix A). Temporal and
environmental metrics are validated but do not change the base score.
Standard library only.
"""

import argparse
import math
import sys
from decimal import Decimal, InvalidOperation

BASE_METRICS = ("AV", "AC", "PR", "UI", "S", "C", "I", "A")

# Allowed values for every metric in a v3.1 vector string (specification section 6).
ALLOWED = {
    "AV": "NALP",
    "AC": "LH",
    "PR": "NLH",
    "UI": "NR",
    "S": "UC",
    "C": "HLN",
    "I": "HLN",
    "A": "HLN",
    "E": "XHFPU",
    "RL": "XUWTO",
    "RC": "XCRU",
    "CR": "XHML",
    "IR": "XHML",
    "AR": "XHML",
    "MAV": "XNALP",
    "MAC": "XLH",
    "MPR": "XNLH",
    "MUI": "XNR",
    "MS": "XUC",
    "MC": "XNLH",
    "MI": "XNLH",
    "MA": "XNLH",
}

# Metric weights (specification section 7.4).
AV_WEIGHT = {"N": 0.85, "A": 0.62, "L": 0.55, "P": 0.2}
AC_WEIGHT = {"L": 0.77, "H": 0.44}
PR_WEIGHT_UNCHANGED = {"N": 0.85, "L": 0.62, "H": 0.27}
PR_WEIGHT_CHANGED = {"N": 0.85, "L": 0.68, "H": 0.5}
UI_WEIGHT = {"N": 0.85, "R": 0.62}
CIA_WEIGHT = {"H": 0.56, "L": 0.22, "N": 0.0}

PREFIX = "CVSS:3.1/"


class InvalidVector(ValueError):
    """The vector string does not follow the v3.1 vector rules."""


def parse_vector(vector):
    """Return a dict of metric -> value, or raise InvalidVector."""
    if not vector.startswith(PREFIX):
        raise InvalidVector("vector must start with " + PREFIX)
    metrics = {}
    for part in vector[len(PREFIX):].split("/"):
        name, sep, value = part.partition(":")
        if not sep or not name or len(value) != 1:
            raise InvalidVector("malformed metric: " + repr(part))
        if name not in ALLOWED:
            raise InvalidVector("unknown metric: " + name)
        if name in metrics:
            raise InvalidVector("metric appears more than once: " + name)
        if value not in ALLOWED[name]:
            raise InvalidVector("invalid value for " + name + ": " + value)
        metrics[name] = value
    missing = [name for name in BASE_METRICS if name not in metrics]
    if missing:
        raise InvalidVector("missing base metric(s): " + ", ".join(missing))
    return metrics


def roundup_tenths(value):
    """Roundup from Appendix A, returned as an integer number of tenths.

    The input is scaled by 100000 and rounded to the nearest integer to
    remove floating point noise. A value with four trailing zeros is already
    a tenth; any other value rounds up to the next tenth.
    """
    int_input = int(math.floor(value * 100000 + 0.5))
    if int_input % 10000 == 0:
        return int_input // 10000
    return int_input // 10000 + 1


def base_score_tenths(metrics):
    """Base score from section 7.1, as an integer number of tenths."""
    changed = metrics["S"] == "C"
    iss = 1 - (
        (1 - CIA_WEIGHT[metrics["C"]])
        * (1 - CIA_WEIGHT[metrics["I"]])
        * (1 - CIA_WEIGHT[metrics["A"]])
    )
    if changed:
        impact = 7.52 * (iss - 0.029) - 3.25 * (iss - 0.02) ** 15
    else:
        impact = 6.42 * iss
    pr_weight = (PR_WEIGHT_CHANGED if changed else PR_WEIGHT_UNCHANGED)[metrics["PR"]]
    exploitability = (
        8.22
        * AV_WEIGHT[metrics["AV"]]
        * AC_WEIGHT[metrics["AC"]]
        * pr_weight
        * UI_WEIGHT[metrics["UI"]]
    )
    if impact <= 0:
        return 0
    if changed:
        return roundup_tenths(min(1.08 * (impact + exploitability), 10))
    return roundup_tenths(min(impact + exploitability, 10))


def severity(tenths):
    """Qualitative severity rating from section 5."""
    if tenths == 0:
        return "None"
    if tenths <= 39:
        return "Low"
    if tenths <= 69:
        return "Medium"
    if tenths <= 89:
        return "High"
    return "Critical"


def format_tenths(tenths):
    return "%d.%d" % (tenths // 10, tenths % 10)


def main(argv):
    parser = argparse.ArgumentParser(
        description="Compute the CVSS v3.1 base score of a vector string."
    )
    parser.add_argument("vector", help='for example "CVSS:3.1/AV:N/AC:L/PR:N/UI:N/S:U/C:H/I:H/A:H"')
    parser.add_argument("--score", help="expected base score; exit 1 when it differs")
    args = parser.parse_args(argv)

    expected = None
    if args.score is not None:
        try:
            expected = Decimal(args.score)
        except InvalidOperation:
            parser.error("--score is not a number: " + args.score)
        if not expected.is_finite():
            parser.error("--score is not a number: " + args.score)

    try:
        metrics = parse_vector(args.vector.strip())
    except InvalidVector as error:
        print("invalid vector: " + str(error), file=sys.stderr)
        return 2

    tenths = base_score_tenths(metrics)
    print(format_tenths(tenths) + " " + severity(tenths))

    if expected is not None and expected != Decimal(tenths) / 10:
        print(
            "score mismatch: computed " + format_tenths(tenths) + ", given " + args.score,
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
