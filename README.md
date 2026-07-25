# Ty Clifford's Content Management System

Ty Clifford's Content Management System, or TCMS, is a dark-neon PHP blog CMS built around portable files, clean URLs, and a dedicated native Mac client.

![TCMS home page](https://tyclifford.com/assets/screenshots/tcms-home.jpg)

## Feature Showcase

- Bludit-style content folders make copying or importing posts simple: `bl-content/pages/<slug>/index.txt`.
- Trusted author rendering parses Markdown while allowing raw HTML, iframes, JavaScript, and executable PHP blocks inside posts/pages.
- A configurable homepage can render trusted content from `bl-content/home/<slug>/index.txt` with latest posts above or below it.
- The public sidebar is configurable from `site.json`, including social links, categories, tags, archives, and a trusted custom Markdown/HTML/JavaScript area.
- Shortcodes include configured media embeds like `[youtube=<id>]` and `[video poster=<poster> file=<file>]`, plus built-in support buttons with `[paypal]` and `[patreon]`.
- Embed support uses `lone-embed.php` for generated full-frame HTML5 video players, while YouTube shortcodes render privacy-friendly iframe embeds.
- The AppKit macOS 12+ client, `TCMS.app`, manages posts, pages, homepages, media, comments, autosave, API login, publishing, updates, and deletes.
- Blog essentials are included: pretty URLs, search, pagination, static pages, tags, categories, social links, moderated comments with captcha/honeypot, SQLite, JSON, and searchable SQLite stats.
- The `/lab/` page demonstrates the trusted renderer with scoped CSS, raw HTML, JavaScript, SVG, tables, forms, repository links, and a local `lone-embed.php` media player.

![TCMS lab page](https://tyclifford.com/assets/screenshots/tcms-lab.jpg)

## Details

TCMS uses a Bludit-style content layout:

```text
bl-content/pages/<slug>/index.txt
bl-content/home/<slug>/index.txt
```

Posts and static pages are Markdown `.txt` files with front matter. Comments and visit stats live in separate SQLite databases, while site configuration and generated indexes are JSON.

Post, page, and homepage bodies are treated as trusted author content. Markdown is rendered while allowing raw HTML, iframes, JavaScript, and executable PHP blocks inside the `.txt` files.

## Copy-Ready `.txt`

Paste this into `bl-content/pages/<slug>/index.txt`, then change the front matter and body copy. The block keeps its visual style scoped to `.tcms-copy-card`, so it can sit beside the neon theme without leaking into the rest of the site.

```txt
---
title: Launch Notes
slug: launch-notes
type: post
status: published
date: 2026-07-15T09:00:00-04:00
modified: 2026-07-15T09:00:00-04:00
category: Notes
tags: [markdown, tcms, launch]
summary: A polished TCMS starter post with copy-friendly publishing metadata.
author: Editor
cover:
allow_comments: true
menu_order: 0
---

<style>
.tcms-copy-card {
    border: 1px solid color-mix(in srgb, var(--accent) 34%, var(--line));
    border-radius: 8px;
    padding: clamp(1rem, 3vw, 1.5rem);
    background:
        linear-gradient(135deg, color-mix(in srgb, var(--accent) 14%, transparent), transparent 42%),
        var(--surface);
}

.tcms-copy-card h2 {
    margin-top: 0;
}

.tcms-copy-card code {
    color: var(--accent);
}
</style>

## Launch Notes

<section class="tcms-copy-card">

### A clean page with a little neon polish

This post is still plain Markdown in a portable `.txt` file, but trusted authors can add scoped HTML and CSS when the page needs a more designed feel.

- Edit the publishing fields above.
- Write Markdown normally.
- Use classes like `tcms-copy-card` for page-local styling.
- Rebuild the index with `php cli/blog.php rebuild` after copying files by hand.

`bl-content/pages/launch-notes/index.txt`

</section>
```

The optional homepage feature is controlled in `config/site.json`. Set `homepage.enabled` to `true`, choose the active folder with `homepage.slug`, and control latest-post placement with `homepage.posts.position` (`above` or `below`) plus `homepage.posts.limit`.

Theme selection is controlled with the top-level `theme` value in `config/site.json`. Use `neon` for the default theme, `halloween` for the Halloween theme, or `fall` for the autumn theme with local CC BY-SA OpenMoji decorations and its own top-nav accent picker.

The public sidebar is controlled in `config/site.json` under `sidebar`. Toggle the whole rail with `sidebar.enabled`, then control `sidebar.sections.social`, `categories`, `tags`, `archive`, and `custom`. The custom section body is rendered through the same trusted Markdown pipeline as posts and pages.

PayPal and Patreon support buttons are configured under `support.paypal` and `support.patreon`; add URLs and edit their labels there. Footer text and the powered-by link are configured under `footer`.

Media shortcodes are declared in `config/shortcodes.php` as a PHP array, with optional JSON overrides in `config/shortcodes.json`. Support buttons are available as built-in shortcodes.

```text
[youtube=dQw4w9WgXcQ]
[video poster=poster.jpg file=file.mp4]
[paypal]
[patreon]
```

`[video]` renders an iframe pointed at `lone-embed.php`, which serves the full-frame HTML5 video player. Bare filenames resolve from `bl-content/uploads`.
`[paypal]` and `[patreon]` render the same accent-aware support buttons used on the homepage. They use `config/site.json` support URLs by default, or accept inline overrides such as `[paypal url="https://paypal.me/example" label="Tip jar"]`.

## Requirements

- PHP 8.1 or newer
- PDO SQLite enabled
- Apache with `mod_rewrite` for `.htaccess` pretty URLs, or the PHP built-in server for local testing

## Local Server

```bash
php -S 127.0.0.1:8080 router.php
```

## CLI

```bash
php cli/blog.php help
php cli/blog.php list --all
php cli/blog.php create "New Post" --status=published --category=Notes --tags=php,markdown
php cli/blog.php update hello-neon --title="Hello Neon"
php cli/blog.php delete old-slug
php cli/blog.php rebuild
```

## Mac Client and API

The native AppKit macOS 12+ client lives in `macclient/`.

![Client](https://tyclifford.com/assets/screenshots/TCMSMac.png)

```bash
cd macclient
./build-app.sh
open TCMS.app
```

Point the client at any TCMS site URL. It will call `api.php` at that site for posts, pages, homepages, media, comments, local autosave, and optional remote draft autosave.

API credentials are stored in the site root `.env` file:

```text
TCMS_API_ENABLED=true
TCMS_API_USERNAME=admin
TCMS_API_PASSWORD=change-this-password
TCMS_API_PASSWORD_HASH=
TCMS_DRAFT_VIEW_KEY=
```

The Mac client authenticates with the `.env` username and password. Use `TCMS_API_PASSWORD_HASH` with `password_hash()` output instead of `TCMS_API_PASSWORD` for production.
Set `TCMS_DRAFT_VIEW_KEY` to a private random value if you want draft posts/pages to be viewable by URL. Draft URLs use `?key=<value>`, and authenticated Mac client copy/open actions use that keyed URL automatically for draft content.

## Comments

Comments are moderated by default and protected by captcha plus a honeypot field.

```bash
php cli/blog.php comments:list --status=pending
php cli/blog.php comments:approve 1
php cli/blog.php comments:spam 2
php cli/blog.php comments:delete 3
```

## Import Bludit

Import from a local directory on the server. The source can be the old Bludit root or the old `bl-content` folder.

```bash
php cli/import-bludit.php /var/www/old-bludit --dry-run
php cli/import-bludit.php /var/www/old-bludit
php cli/import-bludit.php /var/www/old-bludit/bl-content
php cli/import-bludit.php --source=/var/www/old-bludit --overwrite
```

The importer preserves original publish dates, modified dates, post/static-page type, draft/published state, categories, tags, authors, cover image metadata, allow-comments flags, page order, page-local files, and `bl-content/uploads`.

It also scans local comment export files under the old `bl-content/databases` and `bl-content/workspaces` directories. To point it at a specific local comment export:

```bash
php cli/import-bludit.php /var/www/old-bludit --comments=/var/www/old-bludit/comments.json
```

## Stats

Visits are stored in `storage/database/stats.sqlite`, separate from the comments database. The CLI can summarize traffic, show the last 7 days, list top values, and search collected fields such as hashed IP, OS, browser, route, path, referrer, query, device, and status code.

```bash
php cli/blog.php stats:summary
php cli/blog.php stats:days --days=7
php cli/blog.php stats:search --browser=Safari --days=30
php cli/blog.php stats:search --ip=203.0.113.10
php cli/blog.php stats:top --field=os --limit=10
php cli/import-stats-csv.php --source=storage/stats/visits.csv --dry-run
php cli/import-stats-csv.php storage/stats/visits.csv
```

## Apache

The included `.htaccess` enables pretty URLs and blocks direct access to app code, configuration, `.env`, the Mac client source, SQLite, CSV, JSON databases, and Markdown content files.

For a subdirectory install such as `https://example.com/blog`, either place the app in that folder and let the CMS auto-detect the path, or set:

```json
{
  "base_url": "https://example.com/blog",
  "base_path": "/blog"
}
```

`base_path` controls generated links, assets, forms, RSS, and sitemap paths.
