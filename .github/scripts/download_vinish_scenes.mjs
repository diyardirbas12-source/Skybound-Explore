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
    page.setDefaultTimeout(45_000);
    console.log(`Opening official Vinish page: ${scene.page}`);
    await page.goto(scene.page, { waitUntil: "domcontentloaded", timeout: 120_000 });
    await page.locator("body").waitFor();

    // The full-scene card is the first model on each city page. Open its
    // interactive viewer; Vinish generates the download in the page origin.
    const viewLabel = page.getByText("3D view", { exact: true }).first();
    if (await viewLabel.isVisible().catch(() => false)) {
      await viewLabel.click().catch(() => {});
    }

    let downloadLabel = page.getByText("Download GLB", { exact: true }).last();
    try {
      await downloadLabel.waitFor({ state: "visible", timeout: 25_000 });
    } catch {
      const title = page.getByText(scene.title, { exact: true }).first();
      await title.scrollIntoViewIfNeeded();
      await title.click().catch(() => {});
      downloadLabel = page.getByText("Download GLB", { exact: true }).last();
      await downloadLabel.waitFor({ state: "visible", timeout: 45_000 });
    }

    console.log(`Triggering browser-native GLB download for ${scene.title}`);
    const [download] = await Promise.all([
      page.waitForEvent("download", { timeout: 120_000 }),
      downloadLabel.click(),
    ]);
    const destination = path.join(outputDir, `${scene.key}.glb`);
    await download.saveAs(destination);

    const data = await fs.readFile(destination);
    if (data.length < scene.minBytes || data.toString("ascii", 0, 4) !== "glTF") {
      throw new Error(`Invalid or undersized GLB for ${scene.title}: ${data.length} bytes`);
    }
    const version = data.readUInt32LE(4);
    const declaredLength = data.readUInt32LE(8);
    if (version !== 2 || declaredLength !== data.length) {
      throw new Error(`GLB header mismatch for ${scene.title}: version=${version}, declared=${declaredLength}, actual=${data.length}`);
    }
    console.log(`Downloaded and validated ${destination} (${data.length} bytes, glTF 2.0)`);
    await page.close();
  }
} finally {
  await browser.close();
}
