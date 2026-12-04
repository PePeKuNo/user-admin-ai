// Records the demo video for submission. Two browsers are used for the
// "blocked while watching" part; their recordings are cut together with ffmpeg.
//
//   1. registration                     6. another admin blocks this user (2nd browser)
//   2. logout + login                   7. user still sees the list; next action -> login page
//   3. AI answers questions             8. another admin unblocks the user, user signs in again
//   4. AI selects and filters the table 9. select all (incl. current) + block -> login page
//   5. block / unblock another user    10. unique index in the database (real psql output)
//
//   BASE_URL=https://your-app.onrender.com DATABASE_URL="postgres://..." node record.js
//
// Needs the app seeded (bin/rails db:seed) and ANTHROPIC_API_KEY set on the server.
// Output: demo.mp4 in this folder.

const { chromium } = require("playwright");
const { execFileSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");

const BASE_URL = (process.env.BASE_URL || "http://localhost:3000").replace(/\/$/, "");
const DATABASE_URL = process.env.DATABASE_URL || "postgres:///user_admin_development";
const NAME = process.env.DEMO_NAME || "Alex Morgan";
const EMAIL = process.env.DEMO_EMAIL || `alex.morgan.${Date.now().toString(36)}@example.com`;
const PASSWORD = process.env.DEMO_PASSWORD || "1";
const ADMIN_EMAIL = process.env.ADMIN_EMAIL || "cherly_macejkovic@steuber-goyette.test"; // seeded, active
const ADMIN_PASSWORD = process.env.ADMIN_PASSWORD || "password";
const OUT = path.resolve(__dirname, process.env.OUT || "demo.mp4");
const SIZE = { width: 1280, height: 800 };
const AI_TIMEOUT = 180_000;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const rand = (a, b) => a + Math.random() * (b - a);
const step = (s) => console.log(`[${new Date().toISOString().slice(11, 19)}] ${s}`);

// Visible cursor (headless Chromium draws none).
// Both are attached to <html>, so Turbo body swaps keep them; sessionStorage restores them after full loads.
const OVERLAY_SCRIPT = `
(() => {
  const install = () => {
    if (document.getElementById("__cursor")) return;
    const c = document.createElement("div");
    c.id = "__cursor";
    c.innerHTML = '<svg width="13" height="21" viewBox="0 0 13 21" style="display:block;transform:scale(1.15);transform-origin:0 0"><path d="M0.5 0.5 V17.3 L4.6 13.4 L7.3 19.8 L9.6 18.8 L6.9 12.5 H12.3 Z" fill="#fff" stroke="#000" stroke-width="1" stroke-linejoin="miter"/></svg>';
    Object.assign(c.style, { position: "fixed", left: "0", top: "0", zIndex: 2147483647, pointerEvents: "none", transform: "translate(-1px,-1px)" });
    document.documentElement.append(c);
    const pos = JSON.parse(sessionStorage.getItem("__cursor") || '{"x":640,"y":400}');
    const place = (x, y) => { c.style.left = x + "px"; c.style.top = y + "px"; };
    place(pos.x, pos.y);
    addEventListener("mousemove", (e) => { place(e.clientX, e.clientY);
      sessionStorage.setItem("__cursor", JSON.stringify({ x: e.clientX, y: e.clientY })); }, true);
  };
  if (document.readyState === "loading") addEventListener("DOMContentLoaded", install); else install();
})();`;

class Human {
  constructor(page) {
    this.page = page;
    this.x = SIZE.width / 2;
    this.y = SIZE.height / 2;
  }


  // Curved, eased movement, like a hand on a mouse.
  async moveTo(x, y) {
    const sx = this.x, sy = this.y;
    const dist = Math.hypot(x - sx, y - sy);
    if (dist < 2) return;
    const steps = Math.max(12, Math.min(60, Math.round(dist / 12)));
    const bend = rand(-0.25, 0.25) * dist;
    const nx = -(y - sy) / dist, ny = (x - sx) / dist;
    const c1 = { x: sx + (x - sx) * 0.3 + nx * bend, y: sy + (y - sy) * 0.3 + ny * bend };
    const c2 = { x: sx + (x - sx) * 0.7 + nx * bend * 0.5, y: sy + (y - sy) * 0.7 + ny * bend * 0.5 };
    for (let i = 1; i <= steps; i++) {
      const t0 = i / steps;
      const t = t0 < 0.5 ? 4 * t0 ** 3 : 1 - (-2 * t0 + 2) ** 3 / 2;
      const u = 1 - t;
      await this.page.mouse.move(
        u ** 3 * sx + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t ** 3 * x,
        u ** 3 * sy + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t ** 3 * y
      );
      await sleep(rand(8, 18));
    }
    this.x = x;
    this.y = y;
  }

  // Scrolls only when the element is off screen (Playwright's own scroll misbehaves near sticky panels).
  async point(locator) {
    let box = await locator.boundingBox();
    if (!box || box.y < 0 || box.y + box.height > SIZE.height) {
      await locator.scrollIntoViewIfNeeded();
      await sleep(300);
      box = await locator.boundingBox();
    }
    if (!box) throw new Error("Element not visible: " + locator);
    return { x: box.x + box.width * rand(0.35, 0.65), y: box.y + box.height * rand(0.35, 0.65) };
  }

  async hover(locator, pause = 700) {
    const p = await this.point(locator);
    await this.moveTo(p.x, p.y);
    await sleep(pause);
  }

  async click(locator) {
    await this.hover(locator, rand(150, 350));
    await this.page.mouse.down();
    await sleep(rand(60, 120));
    await this.page.mouse.up();
    await sleep(rand(250, 450));
  }

  async type(locator, text) {
    await this.click(locator);
    for (const ch of text) {
      await this.page.keyboard.type(ch);
      await sleep(/[ @._]/.test(ch) ? rand(120, 240) : rand(45, 120));
    }
    await sleep(rand(250, 500));
  }

  async scroll(dy) {
    const stepPx = dy > 0 ? 60 : -60;
    for (let done = 0; Math.abs(done) < Math.abs(dy); done += stepPx) {
      await this.page.mouse.wheel(0, stepPx);
      await sleep(rand(25, 45));
    }
    await sleep(600);
  }
}

// ---- app steps -------------------------------------------------------------

const alertText = (page, text) =>
  page.waitForFunction((t) => document.querySelector(".alert")?.textContent.includes(t), text, { timeout: 30_000 });

async function signIn(human, email, password) {
  const page = human.page;
  await human.type(page.locator("#email_address"), email);
  await human.type(page.locator("#password"), password);
  await human.click(page.getByRole("button", { name: "Sign in" }));
  await page.waitForSelector("table");
  await sleep(1200);
}

const rowByEmail = (page, email) => page.locator("tbody tr", { hasText: email });

async function askAI(human, question) {
  const page = human.page;
  const answers = page.locator(".assistant-bubble-assistant, .assistant-bubble-error");
  const before = await answers.count();
  await human.type(page.locator("[data-assistant-target=input]"), question);
  await page.keyboard.press("Enter");
  await page.waitForFunction(
    (n) => document.querySelectorAll(".assistant-bubble-assistant, .assistant-bubble-error").length > n,
    before, { timeout: AI_TIMEOUT }
  );
  await sleep(800);
  const answer = (await answers.last().textContent()).trim();
  console.log(`    Q: ${question}\n    A: ${answer.replace(/\n/g, " | ")}`);
  // Point at the visible top of the answer without scrolling the page.
  const box = await answers.last().boundingBox();
  if (box) await human.moveTo(box.x + Math.min(box.width * 0.6, 200), Math.min(box.y + 12, SIZE.height - 40));
  await sleep(Math.min(6000, 2500 + answer.length * 25));
  return answer;
}

async function showIndex(page, human) {
  const output = execFileSync("psql", [DATABASE_URL, "-c", "\\d users"], {
    encoding: "utf8", env: { ...process.env, PAGER: "", PSQL_PAGER: "", COLUMNS: "140" },
  });
  const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  const lines = output.split("\n").map((l) => (/UNIQUE/.test(l) ? `<span class="hl">${esc(l)}</span>` : esc(l))).join("\n");

  await page.setContent(`<!doctype html><title>psql</title><style>
    body{margin:0;background:#1e1e1e;font:15px/1.45 "DejaVu Sans Mono",Menlo,Consolas,monospace;color:#d4d4d4}
    .bar{background:#323233;color:#ccc;padding:8px 14px;font:13px system-ui,sans-serif}
    pre{margin:0;padding:16px 18px;white-space:pre}.p{color:#6a9955}.hl{background:#5a4b00;color:#fff}
    #out{display:none}</style>
    <div class="bar">Terminal — psql</div>
    <pre><span class="p">$ </span><span id="cmd"></span><span id="caret">▌</span>
<span id="out">${lines}</span></pre>`);
  await sleep(800);
  for (const ch of `psql "$DATABASE_URL" -c '\\d users'`) {
    await page.evaluate((c) => (document.getElementById("cmd").textContent += c), ch);
    await sleep(rand(45, 120));
  }
  await sleep(500);
  await page.evaluate(() => { document.getElementById("caret").remove(); document.getElementById("out").style.display = "inline"; });
  await sleep(1200);
  await human.hover(page.locator(".hl").first(), 5000);
}

// ---- recording + editing -----------------------------------------------------

async function newRecordedPage(browser, dir) {
  const context = await browser.newContext({ viewport: SIZE, recordVideo: { dir, size: SIZE } });
  await context.addInitScript(OVERLAY_SCRIPT);
  const page = await context.newPage();
  return { context, page, human: new Human(page), startedAt: Date.now() };
}

// Segments are [recording, fromMs, toMs] on the wall clock; ffmpeg cuts and joins them.
function cut(segments, out) {
  const inputs = [...new Set(segments.map((s) => s.file))];
  const filters = segments.map((s, i) => {
    const from = ((s.from - s.startedAt) / 1000).toFixed(2);
    const to = ((s.to - s.startedAt) / 1000).toFixed(2);
    return `[${inputs.indexOf(s.file)}:v]trim=start=${from}:end=${to},setpts=PTS-STARTPTS,fps=25[v${i}]`;
  });
  const concat = segments.map((_, i) => `[v${i}]`).join("") + `concat=n=${segments.length}:v=1:a=0[out]`;
  execFileSync("ffmpeg", ["-y", "-loglevel", "error", ...inputs.flatMap((f) => ["-i", f]),
    "-filter_complex", [...filters, concat].join(";"), "-map", "[out]",
    "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "slow", "-crf", "20", "-movflags", "+faststart", out]);
}

(async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "demo-video-"));
  const browser = await chromium.launch();
  const main = await newRecordedPage(browser, dir);
  const { page, human } = main;
  const segments = [];
  let mark = Date.now();
  const switchTo = (rec) => { const now = Date.now(); segments.push({ rec: switchTo.current, from: mark, to: now }); mark = now; switchTo.current = rec; };
  switchTo.current = main;

  // 1. Registration
  step("registration");
  await page.goto(BASE_URL + "/");
  await sleep(1500);
  await human.click(page.getByRole("link", { name: "Sign up" }));
  await page.waitForURL("**/registration/new", { waitUntil: "commit" });
  await sleep(700);
  await human.type(page.locator("#user_name"), NAME);
  await human.type(page.locator("#user_email_address"), EMAIL);
  await human.type(page.locator("#user_password"), PASSWORD);
  await human.click(page.getByRole("button", { name: "Sign up" }));
  await page.waitForSelector("table");
  await sleep(2500);

  // 2. Logout + login
  step("logout and login");
  await human.click(page.getByRole("button", { name: "Log out" }));
  await page.waitForURL("**/session/new", { waitUntil: "commit" });
  await sleep(1500);
  await signIn(human, EMAIL, PASSWORD);
  await human.hover(page.locator("tbody tr").nth(1).locator("td").nth(4).locator("span"), 1500);
  await human.scroll(500);
  await human.scroll(-500);

  // 3. AI answers questions (numbers come from database tools)
  step("AI questions");
  await askAI(human, "How many users are blocked, and how many are active?");
  await askAI(human, "Which e-mail domain has the most users?");
  await askAI(human, "Who was seen most recently, apart from me?");

  // 4. AI controls the table
  step("AI selects and filters");
  await askAI(human, "Select users with e-mails starting with s or p");
  await sleep(1000);
  await human.hover(page.locator("tbody input:checked").first(), 1500);
  await askAI(human, "Now show only the blocked users whose name starts with M");
  await page.waitForSelector("text=AI filter", { timeout: 30_000 });
  await sleep(2500);
  await human.click(page.getByRole("button", { name: "Remove filter" }));
  await alertText(page, "Filter removed");
  await sleep(1500);

  // 5. Block and unblock a non-current user
  step("block / unblock another user");
  const target = page.locator("tbody tr", { hasNot: page.locator(".badge") })
    .filter({ has: page.locator("td:nth-child(4)", { hasText: "Active" }) })
    .filter({ hasNotText: ADMIN_EMAIL }).nth(1);
  const targetEmail = (await target.locator("td").nth(2).textContent()).trim();
  await human.click(rowByEmail(page, targetEmail).locator("input[type=checkbox]"));
  await human.hover(page.locator("button[data-selection-target=action]", { hasText: "Block" }), 900);
  await human.click(page.locator("button[data-selection-target=action]", { hasText: "Block" }));
  await alertText(page, "blocked.");
  await sleep(800);
  await human.hover(rowByEmail(page, targetEmail).locator("td").nth(3), 2000);
  await human.click(rowByEmail(page, targetEmail).locator("input[type=checkbox]"));
  await human.hover(page.getByRole("button", { name: "Unblock" }), 900);
  await human.click(page.getByRole("button", { name: "Unblock" }));
  await alertText(page, "unblocked.");
  await sleep(800);
  await human.hover(rowByEmail(page, targetEmail).locator("td").nth(3), 2000);

  // 6. Another admin blocks this user from a second browser
  step("second browser blocks the user");
  await sleep(2500);
  const other = await newRecordedPage(browser, dir);
  switchTo(other);
  await other.page.goto(BASE_URL + "/session/new");
  await sleep(1200);
  await signIn(other.human, ADMIN_EMAIL, ADMIN_PASSWORD);
  await other.human.click(rowByEmail(other.page, EMAIL).locator("input[type=checkbox]"));
  await other.human.click(other.page.locator("button[data-selection-target=action]", { hasText: "Block" }));
  await alertText(other.page, "blocked.");
  await other.human.hover(rowByEmail(other.page, EMAIL).locator("td").nth(3), 2500);

  // 7. The blocked user still sees the list; the next action sends them to login
  step("blocked user tries an action");
  switchTo(main);
  await human.scroll(400);
  await human.scroll(-400);
  await human.click(page.locator("tbody tr").nth(3).locator("input[type=checkbox]"));
  await human.click(page.getByRole("button", { name: "Unblock" }));
  await page.waitForURL("**/session/new", { waitUntil: "commit" });
  await alertText(page, "Your account is blocked.");
  await sleep(3000);

  // 8. The other admin unblocks the user, who signs in again
  step("second browser unblocks the user");
  switchTo(other);
  await other.human.click(rowByEmail(other.page, EMAIL).locator("input[type=checkbox]"));
  await other.human.click(other.page.getByRole("button", { name: "Unblock" }));
  await alertText(other.page, "unblocked.");
  await other.human.hover(rowByEmail(other.page, EMAIL).locator("td").nth(3), 2500);
  switchTo(main);
  await signIn(human, EMAIL, PASSWORD);

  // 9. Select all (current user included) and block -> redirect to login
  step("select all and block");
  await human.click(page.getByRole("checkbox", { name: "Select all" }));
  await sleep(900);
  await human.scroll(400);
  await human.scroll(-400);
  await human.click(page.locator("button[data-selection-target=action]", { hasText: "Block" }));
  await page.waitForURL("**/session/new", { waitUntil: "commit" });
  await alertText(page, "Your account is blocked.");
  await sleep(3500);

  // 10. Unique index in the database
  step("unique index in the database");
  await showIndex(page, human);
  switchTo(null);

  // Finish the recordings, then cut them together.
  const files = new Map();
  for (const rec of [main, other]) {
    const video = rec.page.video();
    await rec.context.close();
    files.set(rec, await video.path());
  }
  await browser.close();
  cut(segments.map((s) => ({ file: files.get(s.rec), startedAt: s.rec.startedAt, from: s.from, to: s.to })), OUT);
  fs.rmSync(dir, { recursive: true, force: true });

  console.log(`\nSaved ${OUT}`);
  console.log(`Registered as ${EMAIL}. All users are now blocked: reseed the database (bin/rails db:seed) before submitting.`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
