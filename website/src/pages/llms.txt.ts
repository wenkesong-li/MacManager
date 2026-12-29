import type { APIRoute } from 'astro';
import { FEATURE_PAGES } from '../data/pages';
import { MODULES } from '../data/modules';
import { releaseLabel, REPO_URL } from '../data/release';
import { absolute } from '../lib/url';

// A plain-text summary for AI assistants and other tools that read llms.txt.
export const GET: APIRoute = () => {
  const lines = [
    '# Mac Manager',
    '',
    '> Mac Manager 3.0 is a macOS utility for Apple silicon Macs on macOS 14 or later. It handles desktop shortcuts, screen capture, local services, skills and disk cleanup.',
    '',
    `[Download ${releaseLabel}](${absolute('/download/')}). The current DMG uses a local signature and has no Apple notarization.`,
    `[Source code](${REPO_URL})`,
    `[License](${REPO_URL}/blob/main/LICENSE). New original work covered by the 3.0 terms is for noncommercial use only. Earlier grants and third-party licenses still apply.`,
    '',
    '## Pages',
    `- [Home](${absolute('/')})`,
    `- [All features](${absolute('/features/')})`,
    ...FEATURE_PAGES.map((p) => `- [${p.h1}](${absolute(`/features/${p.slug}/`)}): ${p.description}`),
    `- [Get started](${absolute('/guide/')})`,
    `- [Download](${absolute('/download/')})`,
    `- [Privacy and verification](${absolute('/privacy/')})`,
    '',
    '## Tools',
    ...MODULES.map((m) => `- ${m.name}: ${m.summary}`),
    '',
  ];
  return new Response(lines.join('\n'), { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
};
