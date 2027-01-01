"""Draws docs/img/rounds-light.svg and -dark.svg from the two kept reviews: how many problems the second AI found in each
round, until it approved. Run it again after a change to the logs:

    python3 docs/img/draw_rounds.py
"""

import re
from pathlib import Path

DOCS = Path(__file__).resolve().parents[1]
PLANS = (("PLAN-REVIEW-LOG.md", "PLAN.md", "The first plan of this project"), ("PLAN-REVIEW-LOG-roster.md", "PLAN-roster.md", "Its second plan"))
INKS = {
    "light": {"text": "#1f2328", "quiet": "#59636e", "line": "#d1d9e0", "bar": "#f47230", "good": "#008a17"},
    "dark": {"text": "#f0f6fc", "quiet": "#9198a1", "line": "#3d444d", "bar": "#e76624", "good": "#0aac23"},
}
WIDE, STEP, TALL, BASE = 390, 74, 150, 206  # a plan, a round, the highest bar, and the line the bars stand on


def rounds(log: str) -> list[int]:
    """The numbered findings of each round, before Claude answers. Round 4 of the first review has a single one, and it is
    a bullet point."""
    text, out = (DOCS / log).read_text(encoding="utf-8"), []
    for n in range(1, 6):
        said = re.search(rf"^## Round {n}\b.*?(?=^### Claude|^### Resolution|^## Round {n + 1}\b|\Z)", text, re.M | re.S)[0]
        found = len(re.findall(r"^\d+\. ", said, re.M))
        out.append(found or (len(re.findall(r"^- \[", said, re.M)) if "VERDICT: REVISE" in said else 0))
    return out


def draw(ink: dict) -> str:
    out = []
    for i, (log, plan, title) in enumerate(PLANS):
        x0, found = i * (WIDE + 30), rounds(log)
        seal = re.search(r"final_body_sha256: (\w+)", (DOCS / plan).read_text(encoding="utf-8"))[1]
        out.append(f'<text x="{x0}" y="16" class="b">{title}</text>')
        out.append(f'<path d="M{x0} {BASE}.5H{x0 + 5 * STEP - 14}" stroke="{ink["line"]}"/>')
        for n, count in enumerate(found):
            x, high = x0 + n * STEP, round(TALL * count / 17)
            if count:
                out.append(f'<path d="M{x} {BASE}V{BASE - high + 4}q0-4 4-4h52q4 0 4 4V{BASE}z" fill="{ink["bar"]}"/>')
                out.append(f'<text x="{x + 30}" y="{BASE - high - 8}" class="b" text-anchor="middle">{count}</text>')
            else:
                out.append(f'<path d="M{x + 19} {BASE - 19}l8 8 15-17" fill="none" stroke="{ink["good"]}" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>')
            out.append(f'<text x="{x + 30}" y="{BASE + 20}" class="q" text-anchor="middle">round {n + 1}</text>')
        out.append(f'<text x="{x0}" y="{BASE + 48}" class="q">Approved, and sealed with {seal[:8]}</text>')
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 820 {BASE + 56}" font-family="-apple-system,Segoe UI,Helvetica,Arial,sans-serif">'
        f'<style>text{{font-size:14px;fill:{ink["text"]}}}.q{{font-size:13px;fill:{ink["quiet"]}}}.b{{font-weight:600}}</style>\n'
        + "\n".join(out)
        + "\n</svg>\n"
    )


if __name__ == "__main__":
    for name, ink in INKS.items():
        (DOCS / "img" / f"rounds-{name}.svg").write_text(draw(ink), encoding="utf-8", newline="\n")
    print([rounds(log) for log, *_ in PLANS])
