import { copyFile, mkdir } from 'node:fs/promises';

const output = new URL('../dist/mutari-web/', import.meta.url);
const browser = new URL('browser/', output);
await mkdir(browser, { recursive: true });
// Angular extracts notices for the bundled dependencies outside its browser
// output directory. Vercel serves only browser/, so publish the notices there.
await copyFile(new URL('3rdpartylicenses.txt', output), new URL('third-party-licenses.txt', browser));
await copyFile(new URL('../LICENSE', import.meta.url), new URL('project-license.txt', browser));
