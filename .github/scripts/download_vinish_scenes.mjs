import { chromium } from "playwright";
import fs from "node:fs/promises";
import path from "node:path";

const outputDir = process.argv[2] ?? "godot/godot/assets/city_scenes";
const scenes = [
  {
    key: "new_york_midtown_avenue",
    page: "https://vinish.dev/free-3d-models/usa-cities/new-york-midtown",
    title: "New York Midtown Avenue",
    minBytes: 9_000_000,
  },
  {
    key: "new_york_brownstone_street",
    page: "https://vinish.dev/free-3d-models/usa-cities/new-york-brownstones",
    title: "New York Brownstone Street",
    minBytes: 4_500_000,
  },
  {
    key: "dubai_marina",
    page: "https://vinish.dev/free-3d-models/middle-east-africa-cities/dubai-marina",
    title: "Dubai Marina",
    minBytes: 2_000_000,
  },
  {
    key: "paris_boulevard_and_arch",
    page: "https://vinish.dev/free-3d-models/europe-cities/paris-boulevard-arch",
    title: "Paris Boulevard and Arch",
    minBytes: 2_800_000,
  },
];

await fs.mkdir(outputDir, { recursive: true });
const browser = await chromium.launch({ headless: true });
try {
  const context = await browser.newContext({ acceptDownloads: true });
  for (const scene of scenes) {
    const page = await context.newPage();
    page.setDefaultTimeout(60_000);
    page.on("pageerror", error => console.log(`Page JavaScript error on ${scene.title}: ${error.message}`));
    console.log(`Opening official Vinish page: ${scene.page}`);
    await page.goto(scene.page, { waitUntil: "domcontentloaded", timeout: 120_000 });
    await page.locator("body").waitFor();

    // Open the full-scene model by clicking its preview image. The visible
    // "3D view" caption is not itself the reliable viewer activation target.
    const preview = page.locator("img").filter({ has: page.locator("xpath=..") });
    const sceneImage = page.locator(`img[alt*="${scene.title}"]`).first();
    if (await sceneImage.count()) {
      await sceneImage.scrollIntoViewIfNeeded();
      await sceneImage.click({ timeout: 30_000 });
    } else {
      const sceneHeading = page.getByRole("heading", { name: scene.title, exact: true }).first();
      await sceneHeading.scrollIntoViewIfNeeded();
      await sceneHeading.click({ timeout: 30_000 });
    }

    // The viewer is a page-level modal; wait for its actual download control,
    // not merely for the static caption on the model card.
    const downloadControl = page.locator("a").filter({ hasText: /Download GLB\\s*\\(/ }).last();
    try {
      await downloadControl.waitFor({ state: "visible", timeout: 90_000 });
    } catch (error) {
      const diagnostics = await page.locator("a,button,[role=button]").evaluateAll(nodes =>
        nodes.map(node => ({
          tag: node.tagName,
          text: (node.innerText || node.getAttribute("aria-label") || "").trim().slice(0, 100),
          visible: !!(node.offsetWidth || node.offsetHeight || node.getClientRects().length),
        })).filter(item => item.visible).slice(-35)
      );
      await page.screenshot({ path: path.join(outputDir, `${scene.key}-viewer-error.png`), fullPage: false }).catch(() => {});
      console.log(`Viewer controls found for ${scene.title}: ${JSON.stringify(diagnostics)}`);
      throw new Error(`Official GLB viewer did not expose its Download GLB control for ${scene.title}: ${error.message}`);
    }

    console.log(`Triggering official browser GLB download for ${scene.title}`);
    const [download] = await Promise.all([
      page.waitForEvent("download", { timeout: 120_000 }),
      downloadControl.click(),
    ]);
    const destination = path.join(outputDir, `${scene.key}.glb`);
    await download.saveAs(destination);

    const data = await fs.readFile(destination);
    if (data.length < scene.minBytes || data.toString("ascii", 0, 4) !== "glTF") {
      throw new Error(`Invalid or undersized original GLB for ${scene.title}: ${data.length} bytes`);
    }
    const version = data.readUInt32LE(4);
    const declaredLength = data.readUInt32LE(8);
    if (version !== 2 || declaredLength !== data.length) {
      throw new Error(`GLB header mismatch for ${scene.title}: version=${version}, declared=${declaredLength}, actual=${data.length}`);
    }
    console.log(`Downloaded and validated original Vinish model ${destination} (${data.length} bytes, glTF 2.0)`);
    await page.close();
  }
} finally {
  await browser.close();
}
