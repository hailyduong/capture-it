const STROKE_STYLES = [
  { id: "uniform", name: "Uniform", desc: "Clean constant-width technical stroke" },
  { id: "dashed", name: "Dashed", desc: "Crisp segmented dash pattern" },
  { id: "dotted", name: "Dotted", desc: "Rhythmic circular dot sequence" },
  { id: "sketch", name: "Sketch", desc: "Natural hand-drawn variable-width ink stroke" },
  { id: "spindle", name: "Spindle", desc: "Tapered ends swelling smoothly toward the center" },
  { id: "wave", name: "Wave", desc: "Dual-crest rhythmic thick-and-thin modulation" },
  { id: "chamfer", name: "Chamfer", desc: "Beveled ends with a strong architectural body" },
  { id: "wedge", name: "Wedge", desc: "Bold start tapering cleanly to a sharp tip" },
  { id: "comet", name: "Comet", desc: "Fine tail flaring into a weighted head" },
  { id: "arch", name: "Arch", desc: "Asymmetric calligraphic swell along the arc" }
];

let activeStyle = "sketch";
let activeCap = "arrow";

const pillsContainer = document.getElementById("stylePills");
const previewSvg = document.getElementById("strokePreviewSvg");
const activeStyleName = document.getElementById("activeStyleName");
const activeStyleDesc = document.getElementById("activeStyleDesc");
const capButtons = document.querySelectorAll(".cap-btn");
const copyBuildBtn = document.getElementById("copyBuildBtn");
const themeToggle = document.getElementById("themeToggle");

function getTheme() {
  return document.documentElement.getAttribute("data-theme") === "light" ? "light" : "dark";
}

function updateThemeToggleUI(theme) {
  if (!themeToggle) return;
  const icon = themeToggle.querySelector(".theme-icon");
  const label = themeToggle.querySelector(".theme-label");
  if (theme === "dark") {
    if (icon) icon.textContent = "☀";
    if (label) label.textContent = "Light";
    themeToggle.setAttribute("aria-label", "Switch to light mode");
  } else {
    if (icon) icon.textContent = "☾";
    if (label) label.textContent = "Dark";
    themeToggle.setAttribute("aria-label", "Switch to dark mode");
  }
}

if (themeToggle) {
  updateThemeToggleUI(getTheme());
  themeToggle.addEventListener("click", () => {
    const next = getTheme() === "dark" ? "light" : "dark";
    document.documentElement.setAttribute("data-theme", next);
    localStorage.setItem("captureit-theme", next);
    updateThemeToggleUI(next);
    renderPreview();
  });
}

function widthProfile(styleId, t) {
  switch (styleId) {
    case "uniform":
    case "dashed":
    case "dotted":
      return 1.0;
    case "sketch":
      return 0.48 + 0.62 * Math.sin(Math.PI * t) + 0.16 * Math.sin(t * Math.PI * 5.0);
    case "spindle":
      return 0.15 + 1.15 * Math.sin(Math.PI * t);
    case "wave":
      return 0.55 + 0.55 * Math.sin(t * Math.PI * 3.0) * Math.sin(Math.PI * t);
    case "chamfer":
      if (t < 0.12) return 0.25 + (t / 0.12) * 0.85;
      if (t > 0.88) return 0.25 + ((1 - t) / 0.12) * 0.85;
      return 1.1;
    case "wedge":
      return 1.35 * (1.0 - 0.82 * t);
    case "comet":
      return 0.22 + 1.18 * Math.pow(t, 1.35);
    case "arch":
      return 0.35 + 1.05 * Math.sin(Math.PI * Math.pow(t, 0.8));
    default:
      return 1.0;
  }
}

function cubicBezierPoint(p0, p1, p2, p3, t) {
  const mt = 1 - t;
  const x =
    mt * mt * mt * p0.x +
    3 * mt * mt * t * p1.x +
    3 * mt * t * t * p2.x +
    t * t * t * p3.x;
  const y =
    mt * mt * mt * p0.y +
    3 * mt * mt * t * p1.y +
    3 * mt * t * t * p2.y +
    t * t * t * p3.y;
  return { x, y };
}

function cubicBezierTangent(p0, p1, p2, p3, t) {
  const mt = 1 - t;
  const dx =
    3 * mt * mt * (p1.x - p0.x) +
    6 * mt * t * (p2.x - p1.x) +
    3 * t * t * (p3.x - p2.x);
  const dy =
    3 * mt * mt * (p1.y - p0.y) +
    6 * mt * t * (p2.y - p1.y) +
    3 * t * t * (p3.y - p2.y);
  const len = Math.hypot(dx, dy) || 1;
  return { x: dx / len, y: dy / len };
}

function renderPreview() {
  const style = STROKE_STYLES.find((s) => s.id === activeStyle) || STROKE_STYLES[0];
  activeStyleName.textContent = style.name;
  activeStyleDesc.textContent = style.desc;

  const p0 = { x: 86, y: 132 };
  const p1 = { x: 225, y: 42 };
  const p2 = { x: 405, y: 158 };
  const p3 = { x: 554, y: 74 };

  const baseHalfWidth = 6.5;
  const shadowOffset = { x: 4, y: 6 };
  const isDark = getTheme() === "dark";
  const strokeColor = isDark ? "#3B82F6" : "#2563EB";
  const capOutline = isDark ? "#E2E8F0" : "#1E293B";
  const shadowColor = isDark ? "rgba(0,0,0,0.45)" : "rgba(20,27,41,0.14)";
  const endpointColor = isDark ? "#E2E8F0" : "#1E293B";

  let bodyMarkup = "";

  if (style.id === "uniform" || style.id === "dashed" || style.id === "dotted") {
    const dashAttr =
      style.id === "dashed"
        ? 'stroke-dasharray="16 11"'
        : style.id === "dotted"
          ? 'stroke-dasharray="2 13"'
          : "";
    const d = `M ${p0.x} ${p0.y} C ${p1.x} ${p1.y}, ${p2.x} ${p2.y}, ${p3.x} ${p3.y}`;
    bodyMarkup = `
      <path d="${d}" transform="translate(${shadowOffset.x}, ${shadowOffset.y})"
        fill="none" stroke="${shadowColor}" stroke-width="11" stroke-linecap="round" ${dashAttr} />
      <path d="${d}" fill="none" stroke="${strokeColor}" stroke-width="11" stroke-linecap="round" ${dashAttr} />
    `;
  } else {
    const steps = 64;
    const upper = [];
    const lower = [];
    for (let i = 0; i <= steps; i++) {
      const t = i / steps;
      const pt = cubicBezierPoint(p0, p1, p2, p3, t);
      const tan = cubicBezierTangent(p0, p1, p2, p3, t);
      const nx = -tan.y;
      const ny = tan.x;
      const hw = baseHalfWidth * widthProfile(style.id, t);
      upper.push(`${(pt.x + nx * hw).toFixed(1)},${(pt.y + ny * hw).toFixed(1)}`);
      lower.unshift(`${(pt.x - nx * hw).toFixed(1)},${(pt.y - ny * hw).toFixed(1)}`);
    }
    const points = [...upper, ...lower].join(" ");
    bodyMarkup = `
      <polygon points="${points}" transform="translate(${shadowOffset.x}, ${shadowOffset.y})" fill="${shadowColor}" />
      <polygon points="${points}" fill="${strokeColor}" />
    `;
  }

  let capsMarkup = "";
  const headLen = 24;
  const headSpread = 13;

  if (activeCap === "arrow" || activeCap === "double") {
    const endTan = cubicBezierTangent(p0, p1, p2, p3, 0.99);
    const tip = { x: p3.x + endTan.x * 6, y: p3.y + endTan.y * 6 };
    const left = {
      x: tip.x - endTan.x * headLen - endTan.y * headSpread,
      y: tip.y - endTan.y * headLen + endTan.x * headSpread
    };
    const right = {
      x: tip.x - endTan.x * headLen + endTan.y * headSpread,
      y: tip.y - endTan.y * headLen - endTan.x * headSpread
    };
    capsMarkup += `
      <polygon points="${tip.x.toFixed(1)},${tip.y.toFixed(1)} ${left.x.toFixed(1)},${left.y.toFixed(1)} ${right.x.toFixed(1)},${right.y.toFixed(1)}"
        fill="${strokeColor}" stroke="${capOutline}" stroke-width="2" stroke-linejoin="round" />
    `;
  }

  if (activeCap === "double") {
    const startTan = cubicBezierTangent(p0, p1, p2, p3, 0.01);
    const rev = { x: -startTan.x, y: -startTan.y };
    const tip = { x: p0.x + rev.x * 6, y: p0.y + rev.y * 6 };
    const left = {
      x: tip.x - rev.x * headLen - rev.y * headSpread,
      y: tip.y - rev.y * headLen + rev.x * headSpread
    };
    const right = {
      x: tip.x - rev.x * headLen + rev.y * headSpread,
      y: tip.y - rev.y * headLen - rev.x * headSpread
    };
    capsMarkup += `
      <polygon points="${tip.x.toFixed(1)},${tip.y.toFixed(1)} ${left.x.toFixed(1)},${left.y.toFixed(1)} ${right.x.toFixed(1)},${right.y.toFixed(1)}"
        fill="${strokeColor}" stroke="${capOutline}" stroke-width="2" stroke-linejoin="round" />
    `;
  }

  previewSvg.innerHTML = `
    <g opacity="0.35">
      <circle cx="${p0.x}" cy="${p0.y}" r="4.5" fill="${endpointColor}" />
      <circle cx="${p3.x}" cy="${p3.y}" r="4.5" fill="${endpointColor}" />
    </g>
    ${bodyMarkup}
    ${capsMarkup}
  `;
}

function renderPills() {
  pillsContainer.innerHTML = "";
  STROKE_STYLES.forEach((style) => {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = `style-pill${style.id === activeStyle ? " active" : ""}`;
    btn.textContent = style.name;
    btn.setAttribute("role", "option");
    btn.setAttribute("aria-selected", String(style.id === activeStyle));
    btn.addEventListener("click", () => {
      activeStyle = style.id;
      renderPills();
      renderPreview();
    });
    pillsContainer.appendChild(btn);
  });
}

capButtons.forEach((btn) => {
  btn.addEventListener("click", () => {
    capButtons.forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    activeCap = btn.dataset.cap;
    renderPreview();
  });
});

if (copyBuildBtn) {
  copyBuildBtn.addEventListener("click", async () => {
    const cmd = [
      "git clone https://github.com/hailyduong/capture-it.git",
      "cd capture-it",
      "./scripts/build-app.sh release",
      "cp -R .build/CaptureIt.app /Applications/CaptureIt.app",
      "open /Applications/CaptureIt.app"
    ].join("\n");
    try {
      await navigator.clipboard.writeText(cmd);
      const original = copyBuildBtn.textContent;
      copyBuildBtn.textContent = "Copied!";
      setTimeout(() => {
        copyBuildBtn.textContent = original;
      }, 1800);
    } catch {
      copyBuildBtn.textContent = "Copy manually";
    }
  });
}

renderPills();
renderPreview();
