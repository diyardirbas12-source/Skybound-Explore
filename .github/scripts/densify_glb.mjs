import { NodeIO } from '@gltf-transform/core';
import { ALL_EXTENSIONS } from '@gltf-transform/extensions';

const [inputPath, outputPath] = process.argv.slice(2);
if (!inputPath || !outputPath) {
  throw new Error('Usage: node densify_glb.mjs <input.glb> <output.glb>');
}

const io = new NodeIO().registerExtensions(ALL_EXTENSIONS);
const document = await io.read(inputPath);
const accessors = document.getRoot().listAccessors();
let sparseCount = 0;

for (const accessor of accessors) {
  if (accessor.getSparse()) {
    // NodeIO expands sparse overrides into the accessor's complete typed array
    // while reading. Disabling sparse output writes that array as a dense view.
    if (!accessor.getArray()) {
      throw new Error(`Sparse accessor "${accessor.getName()}" has no expanded data.`);
    }
    accessor.setSparse(false);
    sparseCount += 1;
  }
}

await io.write(outputPath, document);

const verified = await io.read(outputPath);
const remaining = verified.getRoot().listAccessors().filter((accessor) => accessor.getSparse());
if (remaining.length !== 0) {
  throw new Error(`Output still contains ${remaining.length} sparse accessors.`);
}

console.log(`GLB_DENSE_OK: ${inputPath} -> ${outputPath}; expanded ${sparseCount} sparse accessors; verified ${accessors.length} accessors.`);
