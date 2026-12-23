// Dedicated Web Worker for off-main-thread RAR4/RAR5 (.cbr) extraction.
// Caches the active archive buffer inside the worker so paging/reading never
// re-clones tens or hundreds of MB across the main-thread <-> worker boundary.
let modPromise = null;
let wasmPromise = null;
let cachedData = null;

async function ensureLoaded() {
  if (!modPromise) {
    modPromise = import('./node-unrar-js.mjs');
  }
  if (!wasmPromise) {
    wasmPromise = fetch('./unrar.wasm').then((r) => r.arrayBuffer());
  }
  const [mod, wasm] = await Promise.all([modPromise, wasmPromise]);
  return { mod, wasm };
}

self.onmessage = async (event) => {
  const { id, cmd, bytes, entryName } = event.data;
  try {
    const { mod, wasm } = await ensureLoaded();
    if (bytes != null) {
      cachedData = null;
      cachedData = bytes.buffer.slice(
        bytes.byteOffset,
        bytes.byteOffset + bytes.byteLength,
      );
    }
    if (!cachedData) {
      throw new Error('No archive buffer loaded in worker.');
    }
    const extractor = await mod.createExtractorFromData({
      wasmBinary: wasm.slice(0),
      data: cachedData,
    });

    if (cmd === 'listEntries') {
      const list = extractor.getFileList();
      const names = [];
      for (const header of list.fileHeaders) {
        if (!header.flags.directory) {
          names.push(header.name.replace(/\\/g, '/'));
        }
      }
      self.postMessage({ id, ok: true, result: names });
      return;
    }

    if (cmd === 'readEntry') {
      const extracted = extractor.extract({ files: [entryName] });
      for (const file of extracted.files) {
        if (file.extraction) {
          const out = file.extraction;
          self.postMessage({ id, ok: true, result: out }, [out.buffer]);
          return;
        }
      }
      self.postMessage({ id, ok: true, result: null });
      return;
    }

    self.postMessage({ id, ok: false, error: 'Unknown worker command: ' + cmd });
  } catch (err) {
    self.postMessage({
      id,
      ok: false,
      error: err && err.message ? err.message : String(err),
    });
  }
};
