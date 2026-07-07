<?php
declare(strict_types=1);

use NeonBlog\ContentRepository;
use NeonBlog\Markdown;
use NeonBlog\View;

$site = $config->get('site', []);
$social = $config->get('social', []);
$support = $config->get('support', []);
$footer = $config->get('footer', []);
$sidebar = $config->get('sidebar', []);
$sidebar = is_array($sidebar) ? $sidebar : [];
$sidebarSections = is_array($sidebar['sections'] ?? null) ? $sidebar['sections'] : [];
$sidebarSection = static function (string $key, string $defaultTitle, bool $custom = false) use ($sidebarSections): array {
    $section = $sidebarSections[$key] ?? [];
    if (!is_array($section)) {
        $section = ['enabled' => $section];
    }

    $enabledDefault = $custom ? false : true;
    $normalized = [
        'enabled' => ContentRepository::toBool($section['enabled'] ?? $enabledDefault),
        'title' => trim((string) ($section['title'] ?? $defaultTitle)) ?: $defaultTitle,
    ];
    if ($custom) {
        $normalized['body'] = (string) ($section['body'] ?? '');
    }

    return $normalized;
};
$sidebarSocial = $sidebarSection('social', 'Social');
$sidebarCategories = $sidebarSection('categories', 'Categories');
$sidebarTags = $sidebarSection('tags', 'Tags');
$sidebarArchive = $sidebarSection('archive', 'Archive');
$sidebarCustom = $sidebarSection('custom', 'Sidebar', true);
$sidebarCustomBody = trim((string) ($sidebarCustom['body'] ?? ''));
$sidebarCustomHtml = $sidebarCustomBody !== '' ? Markdown::toHtml($sidebarCustomBody) : '';
$facetCategories = is_array($facets['categories'] ?? null) ? $facets['categories'] : [];
$facetTags = is_array($facets['tags'] ?? null) ? $facets['tags'] : [];
$facetArchives = is_array($facets['archives'] ?? null) ? $facets['archives'] : [];
$sidebarEnabled = ContentRepository::toBool($sidebar['enabled'] ?? true);
$sidebarVisible = $sidebarEnabled && (
    ($sidebarSocial['enabled'] && is_array($social) && $social !== [])
    || ($sidebarCategories['enabled'] && $facetCategories !== [])
    || ($sidebarTags['enabled'] && $facetTags !== [])
    || ($sidebarArchive['enabled'] && $facetArchives !== [])
    || ($sidebarCustom['enabled'] && $sidebarCustomHtml !== '')
);
$siteTitle = (string) ($site['title'] ?? "Ty Clifford's Content Management System");
$titleText = isset($title) && $title !== $siteTitle ? $title . ' | ' . $siteTitle : $siteTitle;
$contentItem = isset($item) && is_array($item) ? $item : null;
$homepageItem = isset($homepage_item) && is_array($homepage_item) ? $homepage_item : null;
$description = $contentItem['summary'] ?? $homepageItem['summary'] ?? $site['description'] ?? '';
$baseUrl = $config->baseUrl();
$requestPath = (string) parse_url((string) ($_SERVER['REQUEST_URI'] ?? View::url('')), PHP_URL_PATH);
$canonicalPath = $contentItem !== null ? View::itemUrl($contentItem) : ((($routeType ?? '') === 'home') ? View::url('') : ($requestPath !== '' ? $requestPath : View::url('')));
$canonicalUrl = View::absoluteUrl($canonicalPath, $baseUrl);
$openGraphType = $contentItem !== null ? 'article' : 'website';
$openGraphImage = $contentItem !== null
    ? View::absoluteUrl(View::contentImage($contentItem), $baseUrl)
    : ($homepageItem !== null ? View::absoluteUrl(View::contentImage($homepageItem), $baseUrl) : '');
$postCard = static function (array $entry): void { ?>
    <article class="post-card">
        <div class="post-card__meta">
            <a href="<?= View::url('category/' . ContentRepository::slugify((string) $entry['category'])) ?>" aria-label="Category: <?= View::e($entry['category']) ?>"><?= View::e($entry['category']) ?></a>
            <time datetime="<?= View::e($entry['date']) ?>"><?= View::date((string) $entry['date']) ?></time>
        </div>
        <h2><a href="<?= View::itemUrl($entry) ?>"><?= View::e($entry['title']) ?></a></h2>
        <p><?= View::e($entry['summary']) ?></p>
        <?php if (!empty($entry['tags'])): ?>
            <div class="tag-row" aria-label="Tags">
                <?php foreach ($entry['tags'] as $tag): ?>
                    <a href="<?= View::url('tag/' . ContentRepository::slugify((string) $tag)) ?>"><?= View::e($tag) ?></a>
                <?php endforeach; ?>
            </div>
        <?php endif; ?>
    </article>
<?php };
$renderPagination = static function (array $pagination, callable $url): void { ?>
    <?php if (($pagination['pages'] ?? 1) > 1): ?>
        <nav class="pagination" aria-label="Pagination">
            <?php if ($pagination['has_previous']): ?>
                <a class="pager" href="<?= $url((int) $pagination['previous']) ?>">Previous</a>
            <?php else: ?>
                <span class="pager pager--disabled" aria-disabled="true">Previous</span>
            <?php endif; ?>
            <?php foreach (($pagination['numbers'] ?? []) as $number): ?>
                <?php if ((int) $number === (int) $pagination['page']): ?>
                    <span class="pager pager--current" aria-current="page" aria-label="Page <?= (int) $number ?>"><?= (int) $number ?></span>
                <?php else: ?>
                    <a class="pager pager--number" href="<?= $url((int) $number) ?>" aria-label="Go to page <?= (int) $number ?>"><?= (int) $number ?></a>
                <?php endif; ?>
            <?php endforeach; ?>
            <?php if ($pagination['has_next']): ?>
                <a class="pager" href="<?= $url((int) $pagination['next']) ?>">Next</a>
            <?php else: ?>
                <span class="pager pager--disabled" aria-disabled="true">Next</span>
            <?php endif; ?>
            <span class="pagination__summary">Page <?= (int) $pagination['page'] ?> of <?= (int) $pagination['pages'] ?> · <?= (int) $pagination['per_page'] ?> per page</span>
        </nav>
    <?php endif; ?>
<?php };
$normalizeThemeUrl = static function (string $url): string {
    $url = trim($url);
    if (str_starts_with($url, '/') && !str_starts_with($url, '//')) {
        return View::url(ltrim($url, '/'));
    }

    return $url;
};
$isExternalUrl = static function (string $url): bool {
    return preg_match('#^[a-z][a-z0-9+.-]*:#i', $url) === 1 || str_starts_with($url, '//');
};
$supportIcon = static function (string $network): string {
    if ($network === 'paypal') {
        return '<svg viewBox="0 0 32 32" role="img" aria-hidden="true" focusable="false"><path d="M9.4 25.5h4.1l.9-5.5h3.1c4.7 0 8.1-2.6 8.8-7 .6-3.6-2-6.5-6.3-6.5H11.8L9.4 25.5Z" fill="currentColor" opacity=".45"/><path d="M6.2 27.5h4.1l.9-5.5h3.1c4.7 0 8.1-2.6 8.8-7 .6-3.6-2-6.5-6.3-6.5H8.6L6.2 27.5Zm6.1-9.1.9-6.2h2.9c1.9 0 3 .9 2.8 2.4-.3 2.4-2 3.8-4.5 3.8h-2.1Z" fill="currentColor"/></svg>';
    }

    return '<svg viewBox="0 0 32 32" role="img" aria-hidden="true" focusable="false"><path d="M7 28V4h5.8v24H7Z" fill="currentColor"/><path d="M18.8 4C15 4 12 7.1 12 10.9s3 6.9 6.8 6.9 6.8-3.1 6.8-6.9S22.6 4 18.8 4Z" fill="currentColor"/></svg>';
};
$supportEntries = [];
if (is_array($support)) {
    foreach (['paypal' => 'Donate with PayPal', 'patreon' => 'Join on Patreon'] as $network => $defaultLabel) {
        $entry = $support[$network] ?? [];
        if (!is_array($entry) || !ContentRepository::toBool($entry['enabled'] ?? true)) {
            continue;
        }

        $supportUrl = trim((string) ($entry['url'] ?? ''));
        if ($supportUrl === '') {
            continue;
        }

        $supportEntries[] = [
            'network' => $network,
            'label' => (string) ($entry['label'] ?? $defaultLabel),
            'url' => $normalizeThemeUrl($supportUrl),
            'external' => $isExternalUrl($supportUrl),
        ];
    }
}
$renderSupportButtons = static function (string $class = '') use ($supportEntries, $supportIcon): void { ?>
    <?php if ($supportEntries !== []): ?>
        <div class="<?= View::e(trim('support-buttons ' . $class)) ?>" aria-label="Support links">
            <?php foreach ($supportEntries as $entry): ?>
                <a class="support-button support-button--<?= View::e($entry['network']) ?>" href="<?= View::e($entry['url']) ?>"<?php if ($entry['external']): ?> target="_blank" rel="noopener"<?php endif; ?> aria-label="<?= View::e($entry['label']) ?>">
                    <?= $supportIcon((string) $entry['network']) ?>
                    <span><?= View::e($entry['label']) ?></span>
                </a>
            <?php endforeach; ?>
        </div>
    <?php endif; ?>
<?php };
$renderHomePosts = static function (array $entries, array $pagination, callable $url, string $heading, string $emptyMessage) use ($postCard, $renderPagination): void { ?>
    <section class="home-posts" aria-labelledby="home-posts-title">
        <header class="section-heading">
            <h2 id="home-posts-title"><?= View::e($heading) ?></h2>
        </header>
        <div class="post-grid">
            <?php foreach ($entries as $entry): ?>
                <?php $postCard($entry); ?>
            <?php endforeach; ?>
        </div>
        <?php if (empty($entries)): ?>
            <p class="empty-state" role="status"><?= View::e($emptyMessage) ?></p>
        <?php endif; ?>
        <?php $renderPagination($pagination, $url); ?>
    </section>
<?php };
$footer = is_array($footer) ? $footer : [];
$footerEnabled = ContentRepository::toBool($footer['enabled'] ?? true);
$footerShowSiteTitle = ContentRepository::toBool($footer['show_site_title'] ?? true);
$footerText = trim((string) ($footer['text'] ?? ''));
$poweredBy = $footer['powered_by'] ?? [];
$poweredBy = is_array($poweredBy) ? $poweredBy : [];
$poweredByEnabled = ContentRepository::toBool($poweredBy['enabled'] ?? true);
$poweredByPrefix = trim((string) ($poweredBy['prefix'] ?? 'Powered by'));
$poweredByLabel = trim((string) ($poweredBy['label'] ?? "Ty's CMS"));
$poweredByUrl = trim((string) ($poweredBy['url'] ?? 'https://cms.tyclifford.com'));
?><!doctype html>
<html lang="<?= View::e($site['language'] ?? 'en') ?>">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title><?= View::e($titleText) ?></title>
    <meta name="description" content="<?= View::e($description) ?>">
    <meta property="og:site_name" content="<?= View::e($siteTitle) ?>">
    <meta property="og:title" content="<?= View::e($titleText) ?>">
    <meta property="og:description" content="<?= View::e($description) ?>">
    <meta property="og:type" content="<?= View::e($openGraphType) ?>">
    <meta property="og:url" content="<?= View::e($canonicalUrl) ?>">
    <?php if ($openGraphImage !== ''): ?>
        <meta property="og:image" content="<?= View::e($openGraphImage) ?>">
        <meta property="og:image:alt" content="<?= View::e($titleText) ?>">
    <?php endif; ?>
    <link rel="alternate" type="application/rss+xml" title="<?= View::e($siteTitle) ?> feed" href="<?= View::url('feed.xml') ?>">
    <link rel="stylesheet" href="<?= View::asset('style.css') ?>">
    <script defer src="<?= View::asset('app.js') ?>"></script>
</head>
<body>
    <a class="skip-link" href="#content">Skip to content</a>
    <header class="site-header">
        <a class="brand" href="<?= View::url('') ?>">
            <span class="brand__mark" aria-hidden="true"></span>
            <span>
                <strong><?= View::e($site['title'] ?? "Ty Clifford's Content Management System") ?></strong>
                <small><?= View::e($site['tagline'] ?? '') ?></small>
            </span>
        </a>

        <nav class="main-nav" aria-label="Primary">
            <a href="<?= View::url('') ?>"<?php if (($routeType ?? '') === 'home'): ?> aria-current="page"<?php endif; ?>>Home</a>
            <?php foreach ($navPages as $pageItem): ?>
                <a href="<?= View::itemUrl($pageItem) ?>"<?php if (($slug ?? '') === ($pageItem['slug'] ?? null)): ?> aria-current="page"<?php endif; ?>><?= View::e($pageItem['title']) ?></a>
            <?php endforeach; ?>
            <a href="<?= View::url('feed.xml') ?>">RSS</a>
        </nav>

        <form class="search-form" action="<?= View::url('search') ?>" method="get" role="search" aria-label="Site search">
            <input id="site-search" type="search" name="q" value="<?= View::e($search_query ?? '') ?>" placeholder="Search" autocomplete="off" aria-label="Search posts and pages">
            <button type="submit" aria-label="Search">Go</button>
        </form>

        <div class="theme-tools" role="group" aria-label="Theme controls">
            <button class="mode-toggle" type="button" data-mode-toggle aria-pressed="false">Light</button>
            <?php foreach (['green', 'blue', 'red', 'pink', 'purple', 'orange'] as $accent): ?>
                <button class="swatch swatch--<?= $accent ?>" type="button" data-accent="<?= $accent ?>" aria-pressed="false" aria-label="Use <?= $accent ?> accent"></button>
            <?php endforeach; ?>
        </div>
    </header>

    <main class="site-shell<?= $sidebarVisible ? '' : ' site-shell--wide' ?>" id="content" tabindex="-1">
        <section class="content-lane">
            <?php if ($flash): ?>
                <div class="notice notice--<?= View::e($flash['type']) ?>" role="<?= ($flash['type'] ?? '') === 'error' ? 'alert' : 'status' ?>" aria-live="<?= ($flash['type'] ?? '') === 'error' ? 'assertive' : 'polite' ?>"><?= View::e($flash['message']) ?></div>
            <?php endif; ?>

            <?php if ($template === 'home'): ?>
                <?php
                $homePostsEnabled = !empty($posts_enabled);
                $homePostsPosition = ($posts_position ?? 'below') === 'above' ? 'above' : 'below';
                ?>
                <article class="article homepage">
                    <header class="article__header homepage__header">
                        <p><?= View::e($homepageItem['summary'] ?? $site['description'] ?? '') ?></p>
                        <h1 id="page-title"><?= View::e($heading ?? $title ?? '') ?></h1>
                    </header>
                    <?php if ($homePostsEnabled && $homePostsPosition === 'above'): ?>
                        <?php $renderHomePosts($items, $pagination, $pagination_url, (string) ($posts_heading ?? 'Latest posts'), (string) ($empty_message ?? 'No posts found.')); ?>
                    <?php endif; ?>
                    <?php if (($homepage_html ?? '') !== ''): ?>
                        <div class="markdown homepage__content">
                            <?= $homepage_html ?>
                        </div>
                    <?php else: ?>
                        <p class="empty-state" role="status">No homepage content is published for this homepage slot yet.</p>
                    <?php endif; ?>
                    <?php $renderSupportButtons('homepage__support'); ?>
                    <?php if ($homePostsEnabled && $homePostsPosition === 'below'): ?>
                        <?php $renderHomePosts($items, $pagination, $pagination_url, (string) ($posts_heading ?? 'Latest posts'), (string) ($empty_message ?? 'No posts found.')); ?>
                    <?php endif; ?>
                </article>
            <?php elseif ($template === 'listing'): ?>
                <header class="page-heading">
                    <p><?= View::e($site['description'] ?? '') ?></p>
                    <h1 id="page-title"><?= View::e($heading ?? $title ?? '') ?></h1>
                </header>
                <?php if (($search_query ?? null) !== null): ?>
                    <form class="wide-search" action="<?= View::url('search') ?>" method="get" role="search" aria-label="Search archive">
                        <input id="archive-search" type="search" name="q" value="<?= View::e($search_query) ?>" placeholder="Search" autocomplete="off" aria-label="Search posts and pages">
                        <button type="submit">Search</button>
                    </form>
                <?php endif; ?>
                <div class="post-grid">
                    <?php foreach ($items as $entry): ?>
                        <?php $postCard($entry); ?>
                    <?php endforeach; ?>
                </div>
                <?php if (empty($items)): ?>
                    <p class="empty-state" role="status"><?= View::e($empty_message ?? 'No posts found.') ?></p>
                <?php endif; ?>
                <?php $renderPagination($pagination, $pagination_url); ?>
            <?php elseif ($template === 'single'): ?>
                <article class="article">
                    <header class="article__header">
                        <?php if ($item['type'] === 'post'): ?>
                            <div class="post-card__meta">
                                <a href="<?= View::url('category/' . ContentRepository::slugify((string) $item['category'])) ?>" aria-label="Category: <?= View::e($item['category']) ?>"><?= View::e($item['category']) ?></a>
                                <time datetime="<?= View::e($item['date']) ?>"><?= View::date((string) $item['date']) ?></time>
                                <span><?= View::e($item['author']) ?></span>
                            </div>
                        <?php endif; ?>
                        <h1 id="page-title"><?= View::e($item['title']) ?></h1>
                        <?php if (!empty($item['summary'])): ?>
                            <p><?= View::e($item['summary']) ?></p>
                        <?php endif; ?>
                    </header>
                    <div class="markdown">
                        <?= $item['html'] ?>
                    </div>
                    <?php if (!empty($item['tags'])): ?>
                        <footer class="tag-row article-tags" aria-label="Tags">
                            <?php foreach ($item['tags'] as $tag): ?>
                                <a href="<?= View::url('tag/' . ContentRepository::slugify((string) $tag)) ?>"><?= View::e($tag) ?></a>
                            <?php endforeach; ?>
                        </footer>
                    <?php endif; ?>
                </article>

                <?php if (empty($private_draft) && $config->get('comments.enabled', true) && $item['allow_comments']): ?>
                    <section class="comments" id="comments">
                        <h2>Comments</h2>
                        <?php if (empty($approved_comments)): ?>
                            <p class="empty-state" role="status">No comments yet.</p>
                        <?php endif; ?>
                        <?php foreach ($approved_comments as $comment): ?>
                            <article class="comment">
                                <header>
                                    <strong><?= View::e($comment['author']) ?></strong>
                                    <time datetime="<?= View::e($comment['created_at']) ?>"><?= View::date((string) $comment['created_at'], 'M j, Y g:i a') ?></time>
                                </header>
                                <p><?= nl2br(View::e($comment['body'])) ?></p>
                            </article>
                        <?php endforeach; ?>

                        <form class="comment-form" action="<?= View::url('comment/' . $item['slug']) ?>" method="post">
                            <div class="form-grid">
                                <label>Name <input name="author" required maxlength="120" autocomplete="name"></label>
                                <label>Email <input type="email" name="email" required maxlength="180" autocomplete="email"></label>
                            </div>
                            <label>Website <input type="url" name="site_url" maxlength="220" autocomplete="url"></label>
                            <label class="honey-field" aria-hidden="true">Leave this empty <input name="<?= View::e($config->get('comments.honeypot_field', 'website_url')) ?>" tabindex="-1" autocomplete="off"></label>
                            <label>Comment <textarea name="body" required rows="6" maxlength="5000"></textarea></label>
                            <?php if ($config->get('comments.captcha', true)): ?>
                                <input type="hidden" name="captcha_token" value="<?= View::e($captcha['token']) ?>">
                                <label>Captcha: <?= View::e($captcha['question']) ?> <input name="captcha_answer" required inputmode="numeric" autocomplete="off"></label>
                            <?php endif; ?>
                            <button type="submit">Post Comment</button>
                        </form>
                    </section>
                <?php endif; ?>
            <?php else: ?>
                <section class="error-view">
                    <h1 id="page-title"><?= View::e($title ?? 'Error') ?></h1>
                    <p><?= View::e($message ?? 'Something went wrong.') ?></p>
                </section>
            <?php endif; ?>
        </section>

        <?php if ($sidebarVisible): ?>
        <aside class="side-rail" aria-label="Blog metadata">
            <?php if ($sidebarSocial['enabled'] && is_array($social) && $social !== []): ?>
                <section>
                    <h2><?= View::e($sidebarSocial['title']) ?></h2>
                    <div class="social-list">
                        <?php foreach ($social as $network => $entry): ?>
                            <?php
                            $socialUrl = (string) ($entry['url'] ?? '#');
                            $socialLabel = (string) ($entry['label'] ?? $network);
                            if (str_starts_with($socialUrl, '/') && !str_starts_with($socialUrl, '//')) {
                                $socialUrl = View::url(ltrim($socialUrl, '/'));
                            }
                            ?>
                            <a href="<?= View::e($socialUrl) ?>" rel="me noopener" target="_blank" aria-label="<?= View::e($socialLabel) ?> opens in a new tab"><?= View::e($socialLabel) ?></a>
                        <?php endforeach; ?>
                    </div>
                </section>
            <?php endif; ?>

            <?php if ($sidebarCategories['enabled'] && $facetCategories !== []): ?>
            <section>
                <h2><?= View::e($sidebarCategories['title']) ?></h2>
                <ul class="link-list">
                    <?php foreach ($facetCategories as $category => $count): ?>
                        <li><a href="<?= View::url('category/' . ContentRepository::slugify((string) $category)) ?>"><?= View::e($category) ?></a><span><?= (int) $count ?></span></li>
                    <?php endforeach; ?>
                </ul>
            </section>
            <?php endif; ?>

            <?php if ($sidebarTags['enabled'] && $facetTags !== []): ?>
            <section>
                <h2><?= View::e($sidebarTags['title']) ?></h2>
                <div class="tag-row">
                    <?php foreach ($facetTags as $tag => $count): ?>
                        <a href="<?= View::url('tag/' . ContentRepository::slugify((string) $tag)) ?>"><?= View::e($tag) ?> <?= (int) $count ?></a>
                    <?php endforeach; ?>
                </div>
            </section>
            <?php endif; ?>

            <?php if ($sidebarArchive['enabled'] && $facetArchives !== []): ?>
            <section>
                <h2><?= View::e($sidebarArchive['title']) ?></h2>
                <ul class="link-list">
                    <?php foreach ($facetArchives as $month => $count): ?>
                        <li><a href="<?= View::url('archive/' . str_replace('-', '/', (string) $month)) ?>"><?= View::month((string) $month) ?></a><span><?= (int) $count ?></span></li>
                    <?php endforeach; ?>
                </ul>
            </section>
            <?php endif; ?>

            <?php if ($sidebarCustom['enabled'] && $sidebarCustomHtml !== ''): ?>
                <section>
                    <h2><?= View::e($sidebarCustom['title']) ?></h2>
                    <div class="markdown side-rail__custom">
                        <?= $sidebarCustomHtml ?>
                    </div>
                </section>
            <?php endif; ?>
        </aside>
        <?php endif; ?>
    </main>

    <?php if ($footerEnabled): ?>
        <footer class="site-footer">
            <?php if ($footerShowSiteTitle): ?>
                <span><?= View::e($site['title'] ?? "Ty Clifford's Content Management System") ?></span>
            <?php endif; ?>
            <?php if ($footerText !== ''): ?>
                <span><?= View::e($footerText) ?></span>
            <?php endif; ?>
            <?php if ($poweredByEnabled && $poweredByLabel !== ''): ?>
                <?php
                $poweredHref = $poweredByUrl !== '' ? $normalizeThemeUrl($poweredByUrl) : '';
                $poweredExternal = $poweredByUrl !== '' && $isExternalUrl($poweredByUrl);
                ?>
                <span>
                    <?php if ($poweredByPrefix !== ''): ?><?= View::e($poweredByPrefix) ?> <?php endif; ?>
                    <?php if ($poweredHref !== ''): ?>
                        <a href="<?= View::e($poweredHref) ?>"<?php if ($poweredExternal): ?> rel="noopener" target="_blank"<?php endif; ?>><?= View::e($poweredByLabel) ?></a>.
                    <?php else: ?>
                        <?= View::e($poweredByLabel) ?>.
                    <?php endif; ?>
                </span>
            <?php endif; ?>
        </footer>
    <?php endif; ?>
</body>
</html>
