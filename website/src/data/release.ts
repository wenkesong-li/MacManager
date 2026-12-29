// Look up the public release once at build time. Never treat the local VERSION
// as a published download or guess an asset name when GitHub is unavailable.
const REPO = 'wenkesong-li/MacManager';
export const REPO_URL = `https://github.com/${REPO}`;
export const CHINESE_GUIDE_URL = `${REPO_URL}/blob/main/docs/USER_GUIDE.zh-CN.md`;
export const LANGUAGE_GUIDES_URL = `${REPO_URL}/blob/main/docs/LANGUAGES.md`;

export function guideURL(lang: string, englishPage: string): string {
  if (lang === 'zh-Hans') return CHINESE_GUIDE_URL;
  if (lang === 'en') return englishPage;
  return `${REPO_URL}/blob/main/README.${lang}.md`;
}

export const RELEASES_URL = `${REPO_URL}/releases/latest`;

interface ReleaseInfo {
  version?: string;
  publishedAt?: string;
  dmgURL: string;
  dmgSizeMB?: number;
}

interface GHAsset { name: string; size: number; browser_download_url: string }
interface GHRelease { tag_name: string; published_at: string; assets: GHAsset[] }

async function load(): Promise<ReleaseInfo> {
  const fallback = { dmgURL: RELEASES_URL };
  if (process.env.OFFLINE_BUILD === '1') return fallback;
  try {
    const headers: Record<string, string> = {
      Accept: 'application/vnd.github+json',
      'User-Agent': 'macmanager-website-build',
    };
    if (process.env.GITHUB_TOKEN) headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
    const response = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
      headers, signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const latest = (await response.json()) as GHRelease;
    const version = latest.tag_name.match(/^v?(\d+\.\d+\.\d+)$/)?.[1];
    if (!version) return fallback;
    const name = `MacManager-${version}.dmg`;
    const dmg = latest.assets.find((a) => a.name === name && a.size > 0 &&
      a.browser_download_url === `${REPO_URL}/releases/download/${latest.tag_name}/${name}`);
    if (!dmg) return fallback;
    return {
      version,
      publishedAt: latest.published_at.slice(0, 10),
      dmgURL: dmg.browser_download_url,
      dmgSizeMB: Math.round(dmg.size / 1_000_000),
    };
  } catch {
    console.warn('[release] Linking to the latest GitHub release.');
    return fallback;
  }
}

export const release = await load();
export const releaseLabel = release.version ? `v${release.version} · ${release.dmgSizeMB} MB` : 'GitHub Releases';
