// Writes docs/changelog.md from CHANGELOG.md: every release as a card, with
// its date, summary, Added / Changed / Fixed / Removed, and links to the
// GitHub release and its changes. Generated before every build and dev
// server start; not in git. CHANGELOG.md stays the one place to write.
import { readFileSync, writeFileSync } from 'node:fs';

const root = new URL('../../', import.meta.url);
const REPO = 'https://github.com/jklaiber/kachel';
const source = readFileSync(new URL('CHANGELOG.md', root), 'utf8');

// Link references at the bottom: [0.1.30]: https://…compare/v0.1.29...v0.1.30
const compare = Object.fromEntries(
  [...source.matchAll(/^\[([^\]]+)\]:\s*(\S+)\s*$/gm)].map((m) => [m[1], m[2]]),
);

// Links that point into the repository from CHANGELOG.md's own folder.
const local = { 'config.example.yaml': '/configuration/' };
// Older entries link to the docs' first address: keep them on this site.
const fixLinks = (md) =>
  md.replaceAll('https://jklaiber.github.io/kachel/)', 'https://kachel.app/)').replaceAll('https://jklaiber.github.io/kachel/', '/').replace(/\]\((?!https?:|#|\/)([^)]+)\)/g, (all, path) => `](${local[path] ?? `${REPO}/blob/main/${path}`})`);

const KINDS = ['Added', 'Changed', 'Fixed', 'Removed', 'Deprecated', 'Security'];
const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
  'September', 'October', 'November', 'December'];
const longDate = (iso) => {
  const [y, m, d] = iso.split('-').map(Number);
  return `${d} ${months[m - 1]} ${y}`;
};

/** The releases, newest first: { version, date, summary, sections: [{ kind, body }] } */
function releases() {
  const blocks = source.split(/^## /m).slice(1);
  return blocks.map((block) => {
    const [head, ...rest] = block.split('\n');
    const m = head.match(/^\[([^\]]+)\](?:\s*-\s*(\d{4}-\d{2}-\d{2}))?/);
    if (!m) return null;
    const text = rest.join('\n').replace(/^\[[^\]]+\]:.*$/gm, '').trim();
    const parts = text.split(/^### /m);
    const summary = parts[0].trim();
    const sections = parts.slice(1).map((p) => {
      const [kind, ...body] = p.split('\n');
      return { kind: kind.trim(), body: body.join('\n').trim() };
    }).filter((s) => s.body);
    return { version: m[1], date: m[2], summary, sections };
  }).filter(Boolean);
}

const all = releases();
const unreleased = all.find((r) => r.version === 'Unreleased');
const released = all.filter((r) => r.version !== 'Unreleased' && r.date);
const latest = released[0];

const count = (r, kind) => (r.sections.find((s) => s.kind === kind)?.body.match(/^- /gm) ?? []).length;

function card(r, { upcoming = false } = {}) {
  const id = upcoming ? 'unreleased' : `v${r.version.replaceAll('.', '-')}`;
  const tags = KINDS.map((k) => [k, count(r, k)]).filter(([, n]) => n)
    .map(([k, n]) => `<span class="kc-chip kc-${k.toLowerCase()}">${n} ${k.toLowerCase()}</span>`).join('');
  const links = upcoming
    ? ''
    : `<p class="kc-release-links"><a href="${REPO}/releases/tag/v${r.version}">Release on GitHub</a>${compare[r.version] ? ` · <a href="${compare[r.version]}">All changes</a>` : ''}</p>`;
  const sections = r.sections.map((s) => {
    const kind = KINDS.includes(s.kind) ? s.kind.toLowerCase() : 'other';
    return `<h3 class="kc-kind-head kc-${kind}">${s.kind}</h3>\n\n${fixLinks(s.body)}\n`;
  }).join('\n');
  return `<section class="kc-release${upcoming ? ' kc-upcoming' : ''}${r === latest ? ' kc-latest' : ''}" id="${id}">

## ${upcoming ? 'Coming next' : r.version}

<p class="kc-release-meta">${upcoming ? '<span class="kc-badge">Not released yet</span>' : `<time datetime="${r.date}">${longDate(r.date)}</time>${r === latest ? '<span class="kc-badge">Latest</span>' : ''}`}${tags}</p>

${r.summary ? `<p class="kc-release-summary">${fixLinks(r.summary).replace(/\n/g, ' ')}</p>\n\n` : ''}${sections}
${links}

</section>
`;
}

const page = `---
title: "Changelog"
description: "What changed in each version of Kachel."
editUrl: ${REPO}/edit/main/CHANGELOG.md
tableOfContents: { minHeadingLevel: 2, maxHeadingLevel: 2 }
---

<!-- Generated from CHANGELOG.md by website/scripts/changelog-page.mjs: edit that file. -->

Every version of Kachel, newest first. Kachel tells you when there's a new
one (in the bar's menu and in Settings → About); to upgrade:

\`\`\`bash
brew upgrade --cask kachel
\`\`\`

<div class="kc-stats not-content">
<div class="kc-stat"><b>${latest.version}</b><span>latest, ${longDate(latest.date)}</span></div>
<div class="kc-stat"><b>${released.length}</b><span>releases since ${longDate(released.at(-1).date)}</span></div>
<div class="kc-stat"><b>${released.reduce((n, r) => n + count(r, 'Fixed'), 0)}</b><span>fixes</span></div>
<div class="kc-stat"><b>${released.reduce((n, r) => n + count(r, 'Added'), 0)}</b><span>new features</span></div>
</div>

${unreleased && unreleased.sections.length ? card(unreleased, { upcoming: true }) : ''}
${released.map((r) => card(r)).join('\n')}
`;

writeFileSync(new URL('docs/changelog.md', root), page);
