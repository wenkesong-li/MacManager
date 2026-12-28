import type { HomeStrings } from './types';
import { MODULES } from '../data/modules';

export const en: HomeStrings = {
  meta: {
    title: 'Mac Manager | Desktop tools and local services for macOS',
    description: 'Check disk usage, clean up old builds and run local services. Take screenshots, record your screen and reach your favourite tools from the menu bar.',
  },
  nav: { features: 'Features', guide: 'Guide', privacy: 'Privacy', download: 'Download', github: 'GitHub', menu: 'Menu', skip: 'Skip to content' },
  footer: {
    tagline: 'Open-source utilities for macOS.',
    noTracking: 'This site serves its own fonts, code and images, with no analytics or cookies.',
    languages: 'Languages',
  },
  hero: { title: 'Your Mac, one click away.', download: 'Download for Mac', shotAlt: 'Mac Manager home with system activity and quick actions' },
  modules: {
    heading: 'Explore the tools',
    tabsLabel: 'Categories',
    groups: { developer: 'Developer', desktop: 'Desktop tools', cleanup: 'Cleanup', protection: 'Protection', performance: 'Performance', applications: 'Applications', files: 'Files' },
    items: Object.fromEntries(MODULES.map((m) => [m.id, { name: m.name, summary: m.summary }])),
    more: 'Read the guide',
  },
  guide: {
    heading: 'Start from the M in your menu bar',
    actions: ['Click to check memory, disk space and the Trash.', 'Double-click to open Mac Manager.', 'Right-click to choose a tool.'],
  },
  faq: {
    heading: 'Before you start',
    items: [
      { q: 'Which Mac do I need?', a: 'The current DMG targets Apple silicon and macOS 14 or later. Review the notes for the exact release before installing.' },
      { q: 'How do I get updates?', a: 'Open Settings → About & Updates. Mac Manager checks its GitHub release feed for a signed update and uses a compatible delta when available.' },
      { q: 'Why might a service be unavailable?', a: 'Check its path and configuration in Environment Control. If another tool started it, stop it there first. Service support depends on your installed version.' },
      { q: 'Can I recover removed files?', a: 'Review the confirmation first. Files moved to the Trash can be restored until it is emptied. Permanent actions such as shredding cannot be undone.' },
    ],
  },
  cta: { heading: 'Get Mac Manager', body: 'The current release uses a local signature. It has not been notarized by Apple. macOS may display a warning.' },
};
