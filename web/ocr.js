/* Browser Tesseract or a same-origin loopback RapidOCR service. */
(() => {
  const version = '7.0.0';
  const cdn = 'https://cdn.jsdelivr.net/npm/';
  let enginePromise;
  const workers = new Map();

  function loadEngine() {
    if (globalThis.Tesseract) return Promise.resolve();
    enginePromise ??= new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = `${cdn}tesseract.js@${version}/dist/tesseract.min.js`;
      script.onload = resolve;
      script.onerror = () => {
        script.remove();
        reject(new Error('OCR 엔진을 받지 못했습니다. 인터넷 연결을 확인하세요.'));
      };
      document.head.appendChild(script);
    }).catch(error => { enginePromise = null; throw error; });
    return enginePromise;
  }

  // tesseract.js picks the relaxed-SIMD core where the browser supports it;
  // in Chromium that build aborted with "missing function DotProductSSE"
  // (checked with tesseract.js 7.0.0). Pin the SIMD core, or the plain core
  // where WebAssembly SIMD is unavailable.
  function corePath() {
    const simd = (() => {
      try {
        return WebAssembly.validate(new Uint8Array([0, 97, 115, 109, 1, 0, 0, 0,
          1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10, 10, 1, 8, 0, 65, 0, 253, 15,
          253, 98, 11]));
      } catch (_) {
        return false;
      }
    })();
    return `${cdn}tesseract.js-core@${version}/` +
      (simd ? 'tesseract-core-simd-lstm.wasm.js' : 'tesseract-core-lstm.wasm.js');
  }

  // mode: true = one vertical column (chi_tra_vert), false = whole page,
  // 'line' = one horizontal line (chi_tra, for restacked name glyphs).
  function worker(singleColumn) {
    if (!workers.has(singleColumn)) {
      const line = singleColumn === 'line';
      const initializing = (async () => {
        await loadEngine();
        const instance = await globalThis.Tesseract.createWorker(
          line ? 'chi_tra' : singleColumn ? 'chi_tra_vert' : 'chi_tra_vert+kor', 1, {
            workerPath: `${cdn}tesseract.js@${version}/dist/worker.min.js`,
            corePath: corePath(),
            ...(line
              ? {langPath: new URL('ocr-models/', document.baseURI).href,
                 gzip: false, cachePath: 'jokbo-line-fast-v1'}
              : singleColumn
              ? {langPath: new URL('ocr-models/', document.baseURI).href,
                 gzip: false, cachePath: 'jokbo-best-v1'}
              : {langPath: 'https://tessdata.projectnaptha.com/4.0.0'}),
          });
        try {
          await instance.setParameters({tessedit_pageseg_mode: '5', preserve_interword_spaces: '1'});
          return instance;
        } catch (error) {
          await instance.terminate();
          throw error;
        }
      })().catch(error => { workers.delete(singleColumn); throw error; });
      workers.set(singleColumn, initializing);
    }
    return workers.get(singleColumn);
  }

  let servicePromise;
  async function localService() {
    if (!['127.0.0.1', 'localhost'].includes(globalThis.location?.hostname)) return null;
    servicePromise ??= fetch('/api/ocr/capabilities', {
      signal: AbortSignal.timeout(1500),
    }).then(async response => {
      if (!response.ok) return null;
      const data = await response.json();
      return data.engine === 'rapidocr' ? data : null;
    }).catch(() => null);
    return servicePromise;
  }

  // chi_tra_vert's recognition model expects a glyph rotated with its
  // vertical line. PSM 10 does not perform the layout rotation for us.
  async function rotatedGlyph(path) {
    const image = new Image();
    image.src = path;
    await image.decode();
    const canvas = document.createElement('canvas');
    canvas.width = image.naturalHeight;
    canvas.height = image.naturalWidth;
    const context = canvas.getContext('2d');
    if (!context) throw new Error('글자 이미지를 준비하지 못했습니다.');
    context.translate(0, canvas.height);
    context.rotate(-Math.PI / 2);
    context.drawImage(image, 0, 0);
    return canvas;
  }

  let pending = Promise.resolve();
  function recognize(path, singleColumn, glyph, line = false) {
    const result = pending.then(async () => {
      const service = await localService();
      if (service && !line) {
        const image = await fetch(path);
        if (!image.ok) throw new Error('선택한 이미지 영역을 읽지 못했습니다.');
        const response = await fetch(glyph ? '/api/ocr/glyph' : '/api/ocr', {
          method: 'POST',
          body: await image.blob(),
        });
        const data = await response.json();
        if (!response.ok) throw new Error(data.error || 'PC 한자 판독에 실패했습니다.');
        if (typeof data.raw !== 'string') throw new Error('판독 응답 형식이 올바르지 않습니다.');
        return data.raw;
      }
      const instance = await worker(line ? 'line' : (singleColumn || glyph));
      await instance.setParameters({
        tessedit_pageseg_mode: glyph ? '10' : line ? '7' : '5',
        preserve_interword_spaces: '1',
      });
      const canvas = glyph ? await rotatedGlyph(path) : null;
      try {
        const {data} = await instance.recognize(canvas || path);
        return data.text;
      } finally {
        if (canvas) { canvas.width = 0; canvas.height = 0; }
      }
    });
    pending = result.catch(() => {});
    return result;
  }
  globalThis.jokboRecognize = (path, singleColumn = false) =>
    recognize(path, singleColumn, false);
  globalThis.jokboRecognizeGlyph = path => recognize(path, true, true);
  globalThis.jokboRecognizeLine = path => recognize(path, false, false, true);
})();
