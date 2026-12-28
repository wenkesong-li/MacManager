import { absolute } from './url';
import preview from '../../../assets/social-preview.png';
import { release, REPO_URL } from '../data/release';
import type { FAQ } from '../data/pages';

export function softwareApplication(description: string, inLanguage = 'en') {
  return {
    '@context': 'https://schema.org',
    '@type': 'SoftwareApplication',
    name: 'Mac Manager',
    description,
    applicationCategory: 'UtilitiesApplication',
    operatingSystem: 'macOS 14 or later',
    softwareVersion: release.version,
    datePublished: release.publishedAt,
    downloadUrl: release.dmgURL,
    installUrl: absolute('/download/'),
    url: absolute('/'),
    image: new URL(preview.src, import.meta.env.SITE).href,
    license: 'https://opensource.org/license/bsd-3-clause',
    isAccessibleForFree: true,
    codeRepository: REPO_URL,
    inLanguage,
    offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
  };
}

export function faqPage(faq: FAQ[]) {
  return {
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    mainEntity: faq.map((f) => ({
      '@type': 'Question',
      name: f.q,
      acceptedAnswer: { '@type': 'Answer', text: f.a },
    })),
  };
}

export function breadcrumbs(items: { name: string; path: string }[]) {
  return {
    '@context': 'https://schema.org',
    '@type': 'BreadcrumbList',
    itemListElement: items.map((item, i) => ({
      '@type': 'ListItem',
      position: i + 1,
      name: item.name,
      item: absolute(item.path),
    })),
  };
}
