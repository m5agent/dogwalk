#!/usr/bin/env node
import { readFile, writeFile, readdir, mkdir, stat, realpath } from 'node:fs/promises';
import { resolve, dirname, join, basename, relative, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';
import { createHash } from 'node:crypto';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const repoRoot = resolve(scriptDir, '../..');
const defaultModules = '/Users/yunyu/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules';
const defaultChrome = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

const devices = {
  'iphone-63': {
    width: 1206, height: 2622, label: 'iPhone 6.3 英寸（1206×2622）',
    headerLeft: 120, headerTop: 126, headerWidth: 966,
    headlineSize: 92, subtitleSize: 34, brandSize: 27,
    panelTop: 580, panelMaxWidth: 950, panelMaxHeight: 1916,
    panelPadding: 20, panelRadius: 42, exampleSize: 24, exampleBottom: 42,
  },
  'iphone-69': {
    width: 1320, height: 2868, label: 'iPhone 6.9 英寸（1320×2868）',
    headerLeft: 132, headerTop: 138, headerWidth: 1056,
    headlineSize: 100, subtitleSize: 37, brandSize: 29,
    panelTop: 632, panelMaxWidth: 1040, panelMaxHeight: 2096,
    panelPadding: 22, panelRadius: 46, exampleSize: 26, exampleBottom: 46,
  },
};

const accents = { forest: '#2f7a52', amber: '#d47d32' };
const maximumSourceBytes = 25 * 1024 * 1024;

function argumentsFor(argv) {
  const result = {
    rawDir: join(repoRoot, '.build/store-assets/raw'),
    outputDir: join(repoRoot, 'docs/store-assets/screenshots'),
    config: join(scriptDir, 'titles.json'),
    deviceIDs: Object.keys(devices),
    watchDir: null,
    modulesDir: defaultModules,
    chrome: defaultChrome,
  };
  const names = {
    '--raw-dir': 'rawDir',
    '--output-dir': 'outputDir',
    '--config': 'config',
    '--watch-dir': 'watchDir',
    '--modules-dir': 'modulesDir',
    '--chrome': 'chrome',
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--devices') {
      result.deviceIDs = argv[++i].split(',');
      continue;
    }
    if (!(arg in names) || !argv[i + 1]) throw new Error(`未知选项或缺少值：${arg}`);
    result[names[arg]] = resolve(argv[++i]);
  }
  return result;
}

const htmlEscape = v => String(v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const sha256 = buf => createHash('sha256').update(buf).digest('hex');

function pageValues(device, slide, config, source) {
  const ratio = Math.min(
    (device.panelMaxWidth - 2 * device.panelPadding) / source.width,
    (device.panelMaxHeight - 2 * device.panelPadding) / source.height
  );
  const screenWidth = source.width * ratio;
  const screenHeight = source.height * ratio;
  const panelWidth = screenWidth + 2 * device.panelPadding;
  const panelHeight = screenHeight + 2 * device.panelPadding;
  return {
    DOCUMENT_TITLE: htmlEscape(slide.outputStem),
    WIDTH: device.width,
    HEIGHT: device.height,
    ACCENT: accents[slide.accent] ?? accents.forest,
    HEADER_LEFT: device.headerLeft,
    HEADER_TOP: device.headerTop,
    HEADER_WIDTH: device.headerWidth,
    HEADLINE_SIZE: device.headlineSize,
    SUBTITLE_SIZE: device.subtitleSize,
    BRAND_SIZE: device.brandSize,
    PANEL_LEFT: (device.width - panelWidth) / 2,
    PANEL_TOP: device.panelTop,
    PANEL_WIDTH: panelWidth,
    PANEL_HEIGHT: panelHeight,
    PANEL_PADDING: device.panelPadding,
    PANEL_RADIUS: device.panelRadius,
    SCREEN_WIDTH: screenWidth,
    SCREEN_HEIGHT: screenHeight,
    EXAMPLE_SIZE: device.exampleSize,
    EXAMPLE_BOTTOM: device.exampleBottom,
    BRAND: htmlEscape(config.brand),
    SUBTITLE: htmlEscape(slide.subtitle),
    HEADLINE: slide.headline.map((line, i) => `<span class="headline-line${i === slide.emphasisLine ? ' emphasis' : ''}">${htmlEscape(line)}</span>`).join(''),
    SOURCE_DATA_URL: `data:image/png;base64,${source.buffer.toString('base64')}`,
    SOURCE_ALT: htmlEscape(`${device.label} 实际界面`),
    EXAMPLE_LABEL: htmlEscape(config.exampleLabel),
  };
}

function fillTemplate(template, values) {
  return template.replace(/\{\{([A-Z_]+)\}\}/g, (_, k) => {
    if (!(k in values)) throw new Error(`未知模板参数：${k}`);
    return values[k];
  });
}

async function saveRGB(page, sharp, output, width, height) {
  const captured = await page.screenshot({ type: 'png', animations: 'disabled', clip: { x: 0, y: 0, width, height } });
  const result = await sharp(captured).flatten({ background: '#ffffff' }).removeAlpha().toColourspace('srgb').png({ compressionLevel: 9 }).toBuffer();
  const meta = await sharp(result).metadata();
  if (meta.width !== width || meta.height !== height || meta.channels !== 3 || meta.hasAlpha) {
    throw new Error(`输出尺寸或通道不符预期：${meta.width}x${meta.height}, channels=${meta.channels}, alpha=${meta.hasAlpha}`);
  }
  await writeFile(output, result);
  return { buffer: result, width, height, channels: 3, hasAlpha: false, sha256: sha256(result) };
}

async function renderContactSheet(page, sharp, groups, output) {
  const rows = groups.map(group => {
    const isWatch = group.deviceID.startsWith('watch');
    const maxH = isWatch ? 260 : 574;
    const cellW = isWatch ? 220 : 312;
    const cells = group.images.map(img => `<figure style="width:${cellW}px"><img style="max-height:${maxH}px;max-width:${cellW}px" src="data:image/png;base64,${img.buffer.toString('base64')}" alt="${htmlEscape(img.stem)}"><figcaption>${htmlEscape(img.stem)}</figcaption></figure>`).join('');
    return `<section><h2>${htmlEscape(group.label)}</h2><div class="row">${cells}</div></section>`;
  }).join('');
  const maxCount = Math.max(...groups.map(g => g.images.length));
  const width = Math.max(1200, 80 + 336 * maxCount);
  const height = 80 + groups.reduce((s, g) => s + (g.deviceID.startsWith('watch') ? 380 : 710), 0);
  await page.setViewportSize({ width, height });
  await page.setContent(`<!doctype html><html lang="zh-CN"><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src 'none'; connect-src 'none'"><style>*{box-sizing:border-box}html,body{margin:0;width:${width}px;height:${height}px}body{background:#eef3ec;color:#1e3124;font-family:"PingFang SC",-apple-system,sans-serif;padding:34px 40px}section{margin-bottom:36px}h2{font-size:26px;font-weight:700;margin:0 0 18px}.row{display:flex;gap:24px;align-items:flex-end}figure{margin:0;text-align:center}img{display:block;margin:0 auto;width:auto;height:auto;object-fit:contain;border-radius:14px;box-shadow:0 8px 22px #1d3a281c}figcaption{margin-top:12px;font-size:17px;color:#4e6556}</style></head><body>${rows}</body></html>`, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  return saveRGB(page, sharp, output, width, height);
}

async function main() {
  const options = argumentsFor(process.argv.slice(2));
  const depReq = createRequire(join(options.modulesDir, '.store-artwork-runtime.cjs'));
  const { chromium } = depReq('playwright');
  const sharp = depReq('sharp');
  const config = JSON.parse(await readFile(options.config, 'utf8'));
  const template = await readFile(join(scriptDir, 'template.html'), 'utf8');

  const sources = [];
  for (const deviceID of options.deviceIDs) {
    const device = devices[deviceID];
    const dir = join(options.rawDir, deviceID);
    const files = await readdir(dir, { withFileTypes: true });
    for (const slide of config.slides) {
      const prefix = new RegExp(`^${slide.sourcePrefix}(?:$|[^0-9])`);
      const match = files.find(f => f.isFile() && /\.png$/i.test(f.name) && prefix.test(f.name));
      if (!match) throw new Error(`缺少原图：${dir}/${slide.sourcePrefix}*.png`);
      const p = join(dir, match.name);
      const info = await stat(p);
      if (info.size > maximumSourceBytes) throw new Error(`原图过大：${p}`);
      const buffer = await readFile(p);
      const meta = await sharp(buffer).metadata();
      if (meta.width !== device.width || meta.height !== device.height) {
        throw new Error(`${p} 尺寸为 ${meta.width}×${meta.height}，预期 ${device.width}×${device.height}`);
      }
      sources.push({ deviceID, device, slide, path: p, buffer, width: meta.width, height: meta.height, digest: sha256(buffer) });
    }
  }

  await mkdir(options.outputDir, { recursive: true });
  const browser = await chromium.launch({
    executablePath: options.chrome,
    headless: true,
    args: ['--disable-background-networking', '--no-first-run', '--host-resolver-rules=MAP * ~NOTFOUND'],
  });

  const results = [];
  const groups = options.deviceIDs.map(id => ({ deviceID: id, label: devices[id].label, images: [] }));
  try {
    const context = await browser.newContext({ viewport: { width: 1320, height: 2868 }, deviceScaleFactor: 1, locale: 'zh-CN', colorScheme: 'light' });
    await context.setOffline(true);
    const page = await context.newPage();

    for (const src of sources) {
      const { device, deviceID, slide } = src;
      const outDir = join(options.outputDir, deviceID);
      await mkdir(outDir, { recursive: true });
      await page.setViewportSize({ width: device.width, height: device.height });
      await page.setContent(fillTemplate(template, pageValues(device, slide, config, src)), { waitUntil: 'load' });
      await page.evaluate(() => document.fonts.ready);

      const layout = await page.evaluate(() => {
        const overflow = [...document.querySelectorAll('.headline-line, .subtitle')].some(el => el.scrollWidth > el.clientWidth + 2);
        const h = document.querySelector('header').getBoundingClientRect();
        const p = document.querySelector('.panel').getBoundingClientRect();
        return { overflow, gap: p.top - h.bottom };
      });
      if (layout.overflow || layout.gap < 24) {
        throw new Error(`${deviceID}/${slide.outputStem} 排版溢出或留白不足（overflow=${layout.overflow}, gap=${layout.gap}）`);
      }

      const outPath = join(outDir, `${slide.outputStem}.png`);
      const image = await saveRGB(page, sharp, outPath, device.width, device.height);
      groups.find(g => g.deviceID === deviceID).images.push({ stem: slide.outputStem, buffer: image.buffer });
      results.push({ device: deviceID, slide: slide.id, output: relative(repoRoot, outPath), pixels: [image.width, image.height], channels: image.channels, hasAlpha: image.hasAlpha, sha256: image.sha256 });
      process.stdout.write(`✓ ${deviceID}/${basename(outPath)} (${image.width}×${image.height}, RGB)\n`);
    }

    // 处理 Apple Watch 满屏无透明 RGB PNG
    if (options.watchDir) {
      const watchFiles = (await readdir(options.watchDir)).filter(f => /\.png$/i.test(f)).sort();
      if (watchFiles.length > 0) {
        const watchOutDir = join(options.outputDir, 'apple-watch');
        await mkdir(watchOutDir, { recursive: true });
        const watchGroup = { deviceID: 'apple-watch', label: 'Apple Watch Ultra 4（满屏无透明 RGB）', images: [] };
        for (const f of watchFiles) {
          const rawBuf = await readFile(join(options.watchDir, f));
          const rgbBuf = await sharp(rawBuf).flatten({ background: '#000000' }).removeAlpha().toColourspace('srgb').png({ compressionLevel: 9 }).toBuffer();
          const meta = await sharp(rgbBuf).metadata();
          const outPath = join(watchOutDir, f);
          await writeFile(outPath, rgbBuf);
          watchGroup.images.push({ stem: f.replace(/\.png$/i, ''), buffer: rgbBuf });
          results.push({ device: 'apple-watch', slide: f, output: relative(repoRoot, outPath), pixels: [meta.width, meta.height], channels: meta.channels, hasAlpha: meta.hasAlpha, sha256: sha256(rgbBuf) });
          process.stdout.write(`✓ apple-watch/${f} (${meta.width}×${meta.height}, RGB)\n`);
        }
        groups.push(watchGroup);
      }
    }

    const combinedOut = join(options.outputDir, 'contact-sheet.png');
    await renderContactSheet(page, sharp, groups, combinedOut);
    await writeFile(join(options.outputDir, 'manifest.json'), JSON.stringify({ version: 1, generatedAt: new Date().toISOString(), count: results.length, artwork: results }, null, 2) + '\n');
    process.stdout.write(`✓ 总览图与清单生成完成：${relative(repoRoot, combinedOut)}\n`);
  } finally {
    await browser.close();
  }
}

main().catch(err => {
  process.stderr.write(`✗ 展示图渲染失败：${err.message}\n`);
  process.exitCode = 1;
});
