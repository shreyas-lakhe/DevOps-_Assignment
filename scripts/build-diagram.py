"""Builds docs/architecture-diagram.svg and the editable docs/architecture.drawio from one model.

Standard library only. The SVG uses the subset that scripts/render-diagram.ps1 can render to PNG.
Run: python scripts/build-diagram.py && python scripts/export-docs.py
"""
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

DOCS = Path(__file__).resolve().parent.parent / "docs"
W, H = 1200, 880

KINDS = {
    "delivery": ("#eef3fd", "#1a73e8"),
    "edge": ("#e8f5f3", "#00897b"),
    "app": ("#e9f5ec", "#1e8e3e"),
    "data": ("#fff4e5", "#e8710a"),
    "platform": ("#f4ecfc", "#8430ce"),
    "provider": ("#f1f3f4", "#607d8b"),
}
INK, MUTED, LINE = "#202124", "#5f6368", "#37474f"

svg: list[str] = []
dio: list[str] = []
_id = [1]


def nid() -> str:
    _id[0] += 1
    return f"c{_id[0]}"


def cell(value: str, style: str, x: float, y: float, w: float, h: float) -> None:
    dio.append(
        f'<mxCell id="{nid()}" value={quoteattr(value)} style={quoteattr(style)} vertex="1" parent="1">'
        f'<mxGeometry x="{x}" y="{y}" width="{w}" height="{h}" as="geometry"/></mxCell>'
    )


def rect(x, y, w, h, fill, stroke="none", sw=1.25, rx=6, dash=None) -> None:
    d = f' stroke-dasharray="{dash}"' if dash else ""
    svg.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"{d}/>')


def text(x, y, s, size=12, fill=MUTED, bold=False, anchor="start") -> None:
    b = ' font-weight="bold"' if bold else ""
    svg.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{fill}" text-anchor="{anchor}"{b}>{escape(s)}</text>')


def lane(x, y, w, h, title, color, dash=None) -> None:
    rect(x, y, w, h, "#ffffff", color, 1.25, 8, dash)
    rect(x, y, w, 26, color, "none", 0, 8)
    rect(x, y + 13, w, 13, color, "none", 0, 0)
    text(x + 12, y + 18, title, 13, "#ffffff", True)
    style = f"swimlane;startSize=26;fillColor={color};strokeColor={color};fontColor=#ffffff;fontStyle=1;swimlaneFillColor=#ffffff;rounded=1;arcSize=4;"
    if dash:
        style += "dashed=1;"
    cell(title, style, x, y, w, h)


def band(x, y, w, h, label) -> None:
    rect(x, y, w, h, "#f7f8fa", "none", 0, 4)
    text(x + 10, y + 16, label, 11, "#80868b", True)
    cell(label, "rounded=0;fillColor=#f7f8fa;strokeColor=none;align=left;verticalAlign=top;spacingLeft=8;spacingTop=2;fontSize=10;fontStyle=1;fontColor=#80868b;", x, y, w, h)


def node(x, y, w, h, title, sub, kind) -> None:
    fill, stroke = KINDS[kind]
    rect(x, y, w, h, fill, stroke, 1.25, 6)
    if sub:
        text(x + w / 2, y + h / 2 - 2, title, 14, INK, True, "middle")
        text(x + w / 2, y + h / 2 + 15, sub, 12, MUTED, False, "middle")
        value = f'<b>{escape(title)}</b><br><font style="font-size:11px" color="{MUTED}">{escape(sub)}</font>'
    else:
        text(x + w / 2, y + h / 2 + 5, title, 14, INK, True, "middle")
        value = f"<b>{escape(title)}</b>"
    cell(value, f"rounded=1;arcSize=10;html=1;whiteSpace=wrap;fontSize=13;fontColor={INK};fillColor={fill};strokeColor={stroke};strokeWidth=1.25;", x, y, w, h)


def arrow(points, dash=False) -> None:
    d = " ".join(("M" if i == 0 else "L") + f" {px} {py}" for i, (px, py) in enumerate(points))
    da = ' stroke-dasharray="6 4"' if dash else ""
    svg.append(f'<path d="{d}" fill="none" stroke="{LINE}" stroke-width="1.25"{da} marker-end="url(#arrow)"/>')
    mid = "".join(f'<mxPoint x="{px}" y="{py}"/>' for px, py in points[1:-1])
    style = f"endArrow=block;endFill=1;html=1;rounded=0;strokeColor={LINE};strokeWidth=1.25;" + ("dashed=1;" if dash else "")
    dio.append(
        f'<mxCell id="{nid()}" style={quoteattr(style)} edge="1" parent="1"><mxGeometry relative="1" as="geometry">'
        f'<mxPoint x="{points[0][0]}" y="{points[0][1]}" as="sourcePoint"/>'
        f'<mxPoint x="{points[-1][0]}" y="{points[-1][1]}" as="targetPoint"/>'
        f'<Array as="points">{mid}</Array></mxGeometry></mxCell>'
    )


def label(x, y, s, size=11, anchor="middle", fill=MUTED, bold=False) -> None:
    text(x, y, s, size, fill, bold, anchor)
    w = len(s) * size * 0.58 + 8
    left = x - w / 2 if anchor == "middle" else x
    cell(escape(s), f"text;html=1;align={'center' if anchor == 'middle' else 'left'};verticalAlign=middle;fontSize={size - 1};fontColor={fill};{'fontStyle=1;' if bold else ''}", left, y - size, w, size + 6)


text(20, 34, "Cloud-agnostic, zero-downtime deployment platform", 22, INK, True)
text(20, 56, "One template per stack. AWS (EKS Auto Mode) is the cloud target, kind is the local target.", 13, MUTED)

# Delivery
lane(20, 75, 1160, 191, "DELIVERY, GITOPS AND INFRASTRUCTURE AS CODE", "#1a73e8")
node(40, 110, 150, 56, "Developer", "pull request", "delivery")
node(260, 110, 160, 56, "GitHub repo", "tenants and releases", "delivery")
node(520, 110, 160, 56, "GitHub Actions", "build, scan, sign", "delivery")
node(230, 196, 220, 56, "Argo CD hub", "ApplicationSet per tenant file", "delivery")
node(520, 196, 160, 56, "ECR", "signed image digest", "delivery")
node(760, 196, 220, 56, "Terraform / OpenTofu", "3 layers, S3 state, drift plan", "delivery")
text(760, 128, "Same digest through every stage", 12, INK, True)
text(760, 148, "dev, staging, ring0 (shared), ring1, ring2 (dedicated)", 12, MUTED)

# Stack
lane(20, 300, 1160, 522, "STACK PER TENANT (one region): shared 99.9% or dedicated 99.95%, EU data stays in the EU", "#455a64", "8 5")

band(30, 334, 1140, 78, "EDGE")
node(60, 356, 130, 48, "Clients", "HTTPS", "edge")
node(250, 356, 170, 48, "Route 53 and ACM", "optional, per tenant", "edge")
node(480, 356, 150, 48, "ALB", "TLS, health /readyz", "edge")

band(30, 420, 1140, 110, "APPLICATION (Kubernetes: EKS Auto Mode or kind)")
node(60, 444, 190, 66, "KEDA", "queue depth and CPU", "platform")
node(330, 444, 210, 66, "Worker", "rolling, 90 s drain", "app")
node(640, 444, 160, 66, "Redis queue", "ElastiCache, noeviction", "data")
node(900, 444, 190, 66, "API (Argo Rollout)", "canary 5, 25, 50, 100%", "app")

band(30, 538, 1140, 100, "DATA AND MIGRATIONS")
node(60, 562, 190, 66, "Migration job", "pre-sync, expand-only", "app")
node(330, 562, 760, 66, "PostgreSQL (RDS, Multi-AZ)", "automated backups, point-in-time restore", "data")

band(30, 646, 1140, 80, "PLATFORM LAYER (same on AWS and kind)")
for i, (t, s) in enumerate([
    ("Argo Rollouts", "canary and analysis"),
    ("Kyverno", "admits signed images only"),
    ("External Secrets", "Pod Identity, no keys"),
    ("Prometheus", "per-tenant SLO burn rates"),
    ("Alertmanager", "routes by tenant and severity"),
]):
    node(60 + i * 220, 670, 200, 48, t, s, "platform")

band(30, 734, 1140, 80, "PROVIDER LAYER (cloud specific, not portable)")
for i, t in enumerate(["VPC and subnets", "EKS Auto Mode", "RDS and ElastiCache", "Secrets Manager", "CloudWatch to SNS"]):
    node(60 + i * 220, 758, 200, 48, t, None, "provider")

# Delivery arrows
arrow([(190, 138), (260, 138)])
arrow([(420, 126), (520, 126)])
label(470, 118, "on merge")
arrow([(520, 152), (420, 152)])
label(470, 164, "digest PR")
arrow([(340, 166), (340, 196)])
label(348, 186, "desired state", 11, "start")
arrow([(600, 166), (600, 196)])
arrow([(340, 252), (340, 300)])
label(348, 284, "sync", 11, "start")
arrow([(600, 252), (600, 300)])
label(608, 284, "image pull", 11, "start")
arrow([(870, 252), (870, 300)])
label(878, 284, "apply", 11, "start")

# Stack arrows
arrow([(190, 380), (250, 380)])
label(220, 372, "DNS")
arrow([(420, 380), (480, 380)])
arrow([(630, 380), (995, 380), (995, 444)])
label(812, 372, "HTTPS")
arrow([(900, 477), (800, 477)])
label(850, 469, "enqueue")
arrow([(640, 477), (540, 477)])
label(590, 469, "dequeue")
arrow([(250, 477), (330, 477)], dash=True)
label(290, 469, "scales")
arrow([(435, 510), (435, 562)])
label(443, 540, "SQL", 11, "start")
arrow([(995, 510), (995, 562)])
label(1003, 540, "SQL", 11, "start")
arrow([(250, 595), (330, 595)])

# Legend
for x, kind, name in [
    (30, "delivery", "Delivery and GitOps"),
    (205, "edge", "Edge"),
    (285, "app", "Application"),
    (400, "data", "Managed data"),
    (525, "platform", "Platform layer"),
    (675, "provider", "Provider layer"),
]:
    fill, stroke = KINDS[kind]
    rect(x, 848, 14, 14, fill, stroke, 1.25, 3)
    text(x + 22, 860, name, 12, INK)
    cell("", f"rounded=1;fillColor={fill};strokeColor={stroke};", x, 848, 14, 14)
    cell(name, "text;html=1;align=left;verticalAlign=middle;fontSize=11;", x + 20, 846, 140, 18)

header = (
    f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" font-family="Arial, Helvetica, sans-serif">'
    f'<defs><marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" orient="auto">'
    f'<path d="M0 0 L10 5 L0 10 z" fill="{LINE}"/></marker></defs>'
    f'<rect width="{W}" height="{H}" fill="#ffffff"/>'
)
(DOCS / "architecture-diagram.svg").write_text(header + "\n".join(svg) + "</svg>\n", encoding="utf-8")
(DOCS / "architecture.drawio").write_text(
    '<mxfile host="app.diagrams.net"><diagram name="Architecture" id="architecture">'
    f'<mxGraphModel dx="{W}" dy="{H}" grid="1" gridSize="10" guides="1" page="1" pageWidth="{W}" pageHeight="{H}" math="0" shadow="0">'
    '<root><mxCell id="0"/><mxCell id="1" parent="0"/>' + "".join(dio) + "</root></mxGraphModel></diagram></mxfile>\n",
    encoding="utf-8",
)
print("wrote architecture-diagram.svg and architecture.drawio")
