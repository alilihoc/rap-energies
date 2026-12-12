// Captures de contrôle du logo : bandeau (bureau, mobile, réduit après défilement) et pied de page.
//   node .impeccable/mesures/captures-logo.mjs <dossier-de-sortie>
import { chromium } from 'playwright';
import { mkdirSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { lancer } from '../outils/navigateur.mjs';

const dir = process.argv[2];
if (!dir) { console.error('usage : node captures-logo.mjs <dossier-de-sortie>'); process.exit(1); }
mkdirSync(dir, { recursive: true });
const url = pathToFileURL('template-1/index.html').href;
const browser = await lancer(chromium);
for (const [nom, largeur, hauteur] of [['bureau', 1440, 900], ['mobile', 390, 844]]) {
  const page = await browser.newPage({ viewport: { width: largeur, height: hauteur }, deviceScaleFactor: 2 });
  const erreurs = [];
  page.on('console', (m) => m.type() === 'error' && erreurs.push(m.text()));
  await page.goto(url, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(2300);
  await page.screenshot({ path: `${dir}/${nom}-bandeau.png`, clip: { x: 0, y: 0, width: largeur, height: 260 } });
  await page.evaluate(() => window.scrollTo(0, 700));
  await page.waitForTimeout(700);
  await page.screenshot({ path: `${dir}/${nom}-bandeau-reduit.png`, clip: { x: 0, y: 0, width: largeur, height: 160 } });
  await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
  await page.waitForTimeout(900);
  await page.locator('.pied-logo').scrollIntoViewIfNeeded();
  await page.waitForTimeout(400);
  await page.screenshot({ path: `${dir}/${nom}-pied.png` });
  const etat = await page.evaluate(() => [...document.querySelectorAll('img[src*="logo"], img[src*="symbole"]')].map((i) => `${i.getAttribute('src')} ${i.naturalWidth}×${i.naturalHeight} affiché ${Math.round(i.getBoundingClientRect().width)}`));
  console.log(nom, etat.join(' | '), 'erreurs console :', erreurs.length);
  await page.close();
}
await browser.close();
