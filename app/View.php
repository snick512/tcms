<?php
declare(strict_types=1);

namespace NeonBlog;

final class View
{
    private static string $basePath = '';

    public static function setBasePath(string $basePath): void
    {
        $basePath = '/' . trim($basePath, '/');
        self::$basePath = $basePath === '/' ? '' : $basePath;
    }

    public static function e(mixed $value): string
    {
        return htmlspecialchars((string) $value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }

    /** @param array<string, mixed> $query */
    public static function url(string $path = '', array $query = []): string
    {
        $path = '/' . ltrim($path, '/');
        if ($path !== '/' && str_ends_with($path, '/')) {
            $path = rtrim($path, '/');
        }

        $url = self::$basePath . $path;
        if ($url === '') {
            $url = '/';
        }

        return $query === [] ? $url : $url . '?' . http_build_query($query);
    }

    /** @param array<string, mixed> $item */
    public static function itemUrl(array $item): string
    {
        $slug = (string) ($item['slug'] ?? '');
        return ($item['type'] ?? 'post') === 'page'
            ? self::url($slug)
            : self::url('post/' . $slug);
    }

    public static function asset(string $path): string
    {
        return self::url('themes/neon/assets/' . ltrim($path, '/'));
    }

    public static function absoluteUrl(string $url, string $baseUrl): string
    {
        $url = trim($url);
        if ($url === '') {
            return '';
        }
        if (preg_match('#^[a-z][a-z0-9+.-]*:#i', $url)) {
            return $url;
        }
        if (str_starts_with($url, '//')) {
            $scheme = parse_url($baseUrl, PHP_URL_SCHEME) ?: 'https';
            return $scheme . ':' . $url;
        }

        $path = str_starts_with($url, '/') ? $url : self::url($url);
        $baseUrl = rtrim($baseUrl, '/');

        return $baseUrl === '' ? $path : $baseUrl . $path;
    }

    /** @param array<string, mixed> $item */
    public static function contentImage(array $item): string
    {
        $cover = trim((string) ($item['cover'] ?? ''));
        if ($cover !== '') {
            return $cover;
        }

        $html = (string) ($item['html'] ?? '');
        if ($html !== '') {
            $image = self::firstImageFromHtml($html);
            if ($image !== '') {
                return $image;
            }
        }

        $markdown = (string) ($item['markdown'] ?? '');
        if ($markdown !== '' && preg_match('/!\[[^\]]*]\(([^)\s]+)(?:\s+"[^"]*")?\)/', $markdown, $matches)) {
            return trim((string) $matches[1], '<>');
        }

        return '';
    }

    private static function firstImageFromHtml(string $html): string
    {
        if (class_exists(\DOMDocument::class)) {
            $previous = function_exists('libxml_use_internal_errors') ? libxml_use_internal_errors(true) : null;
            $document = new \DOMDocument();
            $loaded = $document->loadHTML('<?xml encoding="UTF-8">' . $html);
            if (function_exists('libxml_clear_errors')) {
                libxml_clear_errors();
            }
            if ($previous !== null && function_exists('libxml_use_internal_errors')) {
                libxml_use_internal_errors($previous);
            }
            if ($loaded) {
                $images = $document->getElementsByTagName('img');
                if ($images->length > 0) {
                    return html_entity_decode((string) $images->item(0)?->getAttribute('src'), ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
                }
            }
        }

        if (preg_match('/<img\b[^>]*\bsrc=(["\'])(.*?)\1/i', $html, $matches)) {
            return html_entity_decode((string) $matches[2], ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
        }
        if (preg_match('/<img\b[^>]*\bsrc=([^\s>]+)/i', $html, $matches)) {
            return html_entity_decode(trim((string) $matches[1], '"\''), ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
        }

        return '';
    }

    public static function date(string $iso, string $format = 'M j, Y'): string
    {
        $time = strtotime($iso);
        return $time ? date($format, $time) : $iso;
    }

    public static function month(string $yearMonth): string
    {
        $time = strtotime($yearMonth . '-01');
        return $time ? date('F Y', $time) : $yearMonth;
    }

    public static function classIf(bool $condition, string $class): string
    {
        return $condition ? ' ' . $class : '';
    }
}
