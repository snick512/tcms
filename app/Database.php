<?php
declare(strict_types=1);

namespace NeonBlog;

use PDO;

final class Database
{
    public static function connect(string $path): PDO
    {
        $pdo = self::pdo($path);
        self::migrateComments($pdo);

        return $pdo;
    }

    public static function connectStats(string $path): PDO
    {
        $pdo = self::pdo($path);
        self::migrateStats($pdo);

        return $pdo;
    }

    private static function pdo(string $path): PDO
    {
        $dir = dirname($path);
        if (!is_dir($dir)) {
            mkdir($dir, 0775, true);
        }

        $pdo = new PDO('sqlite:' . $path);
        $pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
        $pdo->exec('PRAGMA foreign_keys = ON');
        $pdo->exec('PRAGMA journal_mode = WAL');

        return $pdo;
    }

    private static function migrateComments(PDO $pdo): void
    {
        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS comments (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                slug TEXT NOT NULL,
                author TEXT NOT NULL,
                email TEXT NOT NULL,
                website TEXT DEFAULT "",
                body TEXT NOT NULL,
                status TEXT NOT NULL DEFAULT "pending",
                ip_hash TEXT NOT NULL DEFAULT "",
                user_agent TEXT NOT NULL DEFAULT "",
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            )'
        );

        $pdo->exec('CREATE INDEX IF NOT EXISTS comments_slug_status_idx ON comments(slug, status)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS comments_status_created_idx ON comments(status, created_at)');
    }

    private static function migrateStats(PDO $pdo): void
    {
        $pdo->exec(
            'CREATE TABLE IF NOT EXISTS visits (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                recorded_at TEXT NOT NULL,
                local_date TEXT NOT NULL,
                local_time TEXT NOT NULL,
                request_id TEXT NOT NULL,
                ip_hash TEXT NOT NULL DEFAULT "",
                method TEXT NOT NULL DEFAULT "GET",
                path TEXT NOT NULL DEFAULT "",
                route_type TEXT NOT NULL DEFAULT "",
                slug TEXT NOT NULL DEFAULT "",
                query TEXT NOT NULL DEFAULT "",
                referrer TEXT NOT NULL DEFAULT "",
                referrer_host TEXT NOT NULL DEFAULT "",
                user_agent TEXT NOT NULL DEFAULT "",
                browser TEXT NOT NULL DEFAULT "",
                browser_version TEXT NOT NULL DEFAULT "",
                os TEXT NOT NULL DEFAULT "",
                os_version TEXT NOT NULL DEFAULT "",
                device TEXT NOT NULL DEFAULT "",
                status_code INTEGER NOT NULL DEFAULT 200
            )'
        );

        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_recorded_at_idx ON visits(recorded_at)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_request_id_idx ON visits(request_id)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_local_date_idx ON visits(local_date)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_ip_hash_idx ON visits(ip_hash)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_route_type_idx ON visits(route_type)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_path_idx ON visits(path)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_browser_idx ON visits(browser)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_os_idx ON visits(os)');
        $pdo->exec('CREATE INDEX IF NOT EXISTS visits_status_code_idx ON visits(status_code)');
    }
}
