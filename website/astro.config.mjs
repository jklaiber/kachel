// The website: a home page of its own (src/pages/index.astro) and the
// documentation, written in ../docs as Markdown, shown with Starlight.
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import starlightLinksValidator from 'starlight-links-validator';
import { satteri } from '@astrojs/markdown-satteri';
import kachelMarkdown from './src/plugins/kachel-markdown.mjs';

export default defineConfig({
  site: 'https://kachel.app',
  trailingSlash: 'always',
  // Keycaps for shortcuts, pictures for the layouts (see the plugin).
  markdown: { processor: satteri({ hastPlugins: [kachelMarkdown] }) },
  integrations: [
    starlight({
      title: 'Kachel',
      description: 'A tiling window manager for macOS: the workflow of a Linux tiling window manager, the feel of a Mac app.',
      logo: { src: '../docs/images/icon.svg' },
      favicon: '/favicon.svg',
      // The picture a shared link shows (scripts/og-image.swift draws it).
      head: [
        { tag: 'meta', attrs: { property: 'og:image', content: 'https://kachel.app/og.png' } },
        { tag: 'meta', attrs: { property: 'og:image:width', content: '1200' } },
        { tag: 'meta', attrs: { property: 'og:image:height', content: '630' } },
        { tag: 'meta', attrs: { property: 'og:image:alt', content: 'Kachel: every window in its place. A Mac desktop with three tiled windows and the bar.' } },
        // A link to a question in the FAQ (/faq/#sip) opens it.
        { tag: 'script', content: "function kcOpen(){var t=document.getElementById(decodeURIComponent(location.hash.slice(1)));if(t&&t.tagName==='DETAILS'){t.open=true;t.scrollIntoView();}}addEventListener('hashchange',kcOpen);addEventListener('DOMContentLoaded',kcOpen);" },
      ],
      social: [{ icon: 'github', label: 'GitHub', href: 'https://github.com/jklaiber/kachel' }],
      editLink: { baseUrl: 'https://github.com/jklaiber/kachel/edit/main/' },
      routeMiddleware: './src/routeData.ts',
      customCss: ['./src/styles/docs.css'],
      expressiveCode: { styleOverrides: { borderRadius: '0.75rem' } },
      // Broken links (and #anchors) fail the build, like `mkdocs build --strict` did.
      plugins: [starlightLinksValidator()],
      sidebar: [
        { label: 'Getting started', slug: 'getting-started' },
        { label: 'Coming from…', slug: 'coming-from' },
        {
          label: 'Windows and workspaces',
          items: [
            { label: 'Workspaces and displays', slug: 'workspaces' },
            { label: 'Display setups', slug: 'setups' },
            { label: 'Layouts', slug: 'layouts' },
            { label: 'Keys', slug: 'keys' },
            { label: 'Mouse and trackpad', slug: 'mouse-and-trackpad' },
            { label: 'Window search and app rules', slug: 'window-search-and-rules' },
            { label: 'Scratchpads', slug: 'scratchpads' },
            { label: 'Projects', slug: 'projects' },
          ],
        },
        {
          label: 'The bar',
          items: [
            { label: 'The bar', slug: 'bar' },
            { label: 'The bar menu', slug: 'menu' },
            { label: 'Writing scripts', slug: 'scripts' },
          ],
        },
        {
          label: 'Automation',
          items: [
            { label: 'Command line', slug: 'command-line' },
            { label: 'Scripting API', slug: 'api' },
            { label: 'Shortcuts and links', slug: 'shortcuts' },
          ],
        },
        {
          label: 'Configuration',
          items: [
            { label: 'Settings and config.yaml', slug: 'settings' },
            { label: 'Reference', slug: 'configuration' },
          ],
        },
        {
          label: 'Help',
          items: [
            { label: 'FAQ', slug: 'faq' },
            { label: 'Troubleshooting', slug: 'troubleshooting' },
            { label: 'Changelog', slug: 'changelog' },
          ],
        },
        {
          label: 'Contribute',
          items: [
            { label: 'Start here', slug: 'development' },
            { label: 'Architecture', slug: 'architecture' },
            { label: 'Testing', slug: 'testing' },
          ],
        },
      ],
    }),
  ],
});
