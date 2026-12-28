// @ts-check
import { defineConfig } from 'astro/config';
import sitemap from '@astrojs/sitemap';
import { LOCALES } from './src/i18n/locales.mjs';

// Default to the project's GitHub Pages path when building for deployment.
// Other hosts can override SITE_URL and SITE_BASE.
const SITE = process.env.SITE_URL ?? 'https://wenkesong-li.github.io';
const BASE = process.env.SITE_BASE ?? '/MacManager';

export default defineConfig({
  site: SITE,
  base: BASE,
  trailingSlash: 'always',
  build: { format: 'directory', inlineStylesheets: 'always' },
  compressHTML: true,
  prefetch: false,
  integrations: [
    sitemap({
      i18n: {
        defaultLocale: 'en',
        locales: Object.fromEntries(LOCALES.map((l) => [l.code, l.hreflang])),
      },
      filter: (page) => !page.includes('/404'),
    }),
  ],
  image: {
    // Responsive images are generated at build time; nothing is fetched by
    // visitors' browsers from anywhere but this site.
    responsiveStyles: true,
  },
});
