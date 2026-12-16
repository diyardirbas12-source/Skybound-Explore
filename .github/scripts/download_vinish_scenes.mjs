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

    // Open the full-scene model card using its explicit card action.
    // The preview image itself can be a plain image link rather than the
    // interactive viewer trigger, so record its DOM ancestry for diagnostics.
    const sceneImage = page.locator(`img[alt*="${scene.title}"]`).first();
    if (!(await sceneImage.count())) {
      throw new Error(`Could not locate the full-scene preview image for ${scene.title}`);
    }
    await sceneImage.scrollIntoViewIfNeeded();
    const previewInfo = await sceneImage.evaluate(img => ({
      alt: img.getAttribute("alt"),
      imageUrl: img.currentSrc || img.src,
      anchorHref: img.closest("a")?.href ?? null,
      clickableAncestor: img.closest("a,button,[role=button]")?.outerHTML?.slice(0, 900) ?? null,
    }));
    console.log(`Full-scene preview DOM for ${scene.title}: ${JSON.stringify(previewInfo)}`);

    // The current Vinish page opens its model viewer from the explicit
    // button inside the preview figure. The "View and download" text is a
    // section label, not the viewer trigger; clicking it leaves the page
    // unchanged and causes the download wait to time out.
    const viewerButton = sceneImage.locator(
      "xpath=ancestor::figure[contains(@class,'fm-view')]//button[contains(@class,'fm-open')]"
    );
    await viewerButton.waitFor({ state: "visible", timeout: 30_000 });
    await viewerButton.scrollIntoViewIfNeeded();
    await viewerButton.click({ timeout: 30_000 });

    // The viewer injects its download link only after the actual model modal
    // has opened. Match the label case-insensitively across provider wording.
    const downloadControl = page.getByRole("link", { name: /download glb/i }).last();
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
