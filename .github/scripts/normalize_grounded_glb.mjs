import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';
import { center, dequantize, getBounds } from '@gltf-transform/functions';

const [inputPath, minimumHeightArg] = process.argv.slice(2);
if (!inputPath) throw new Error('Usage: node normalize_grounded_glb.mjs MODEL.glb [MINIMUM_HEIGHT]');
const minimumHeight = minimumHeightArg === undefined ? 2.0 : Number(minimumHeightArg);
if (!Number.isFinite(minimumHeight) || minimumHeight <= 0) throw new Error('MINIMUM_HEIGHT must be positive.');

const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const document = await io.read(inputPath);
const root = document.getRoot();
const scene = root.listScenes()[0];
if (!scene) throw new Error(`GLB has no scene: ${inputPath}`);

const beforeBounds = getBounds(scene);
const beforeSize = beforeBounds.max.map((value, index) => value - beforeBounds.min[index]);
if (beforeSize.some((value) => !Number.isFinite(value) || value <= 0.01) || beforeSize[1] < minimumHeight) {
  throw new Error(`Invalid source bounds for ${inputPath}: ${JSON.stringify(beforeBounds)}`);
}
const beforeMaterials = root.listMaterials().length;
const beforeTextures = root.listTextures().length;

// Keep exported image resource names short and deterministic. Some source GLBs
// encode extremely long material/texture labels; Godot derives imported image
// filenames from those labels and can exceed filesystem/path limits, leaving
// missing .md5 sidecars and broken textures during headless import.
root.listTextures().forEach((texture, index) => {
  texture.setName(`tex_${String(index + 1).padStart(3, '0')}`);
});

await document.transform(dequantize(), center({ pivot: 'below' }));

const afterBounds = getBounds(scene);
const afterSize = afterBounds.max.map((value, index) => value - afterBounds.min[index]);
if (Math.abs(afterBounds.min[1]) > 0.025 || afterSize.some((value) => !Number.isFinite(value) || value <= 0.01) || afterSize[1] < minimumHeight) {
  throw new Error(`Grounded pivot validation failed for ${inputPath}: ${JSON.stringify(afterBounds)}`);
}
if (root.listMaterials().length < beforeMaterials || (beforeTextures > 0 && root.listTextures().length === 0)) {
  throw new Error(`PBR materials/textures were lost while centering ${inputPath}`);
}

const outputPath = inputPath.replace(/\.glb$/i, '.centered.glb');
await io.write(outputPath, document);
const verified = await io.read(outputPath);
const verifiedScene = verified.getRoot().listScenes()[0];
const verifiedBounds = getBounds(verifiedScene);
if (Math.abs(verifiedBounds.min[1]) > 0.025) {
  throw new Error(`Written GLB is not grounded: ${JSON.stringify(verifiedBounds)}`);
}
await (await import('node:fs/promises')).rename(outputPath, inputPath);
console.log(
  `GLB_GROUNDED_PBR_OK path=${inputPath} size=${afterSize.map((v) => v.toFixed(3)).join('x')}m ` +
  `materials=${root.listMaterials().length} textures=${root.listTextures().length}`
);
