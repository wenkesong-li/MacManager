import type { GroupId } from '../data/modules';

export interface HomeStrings {
  meta: { title: string; description: string };
  nav: { features: string; guide: string; privacy: string; download: string; github: string; menu: string; skip: string };
  footer: { tagline: string; noTracking: string; languages: string };
  hero: { title: string; download: string; shotAlt: string };
  modules: {
    heading: string;
    tabsLabel: string;
    groups: Record<GroupId, string>;
    items: Record<string, { name: string; summary: string }>;
    more: string;
  };
  guide: {
    heading: string;
    actions: [string, string, string];
  };
  faq: { heading: string; items: { q: string; a: string }[] };
  cta: { heading: string; body: string };
  englishOnly?: string;
}
