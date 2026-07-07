#!/usr/bin/env php
<?php
declare(strict_types=1);

use NeonBlog\Database;
use NeonBlog\Stats;

$app = require dirname(__DIR__) . '/app/bootstrap.php';

[$args, $opts] = parseArguments(array_slice($_SERVER['argv'] ?? [], 1));

if (isset($opts['help']) || isset($opts['h'])) {
    help();
    exit(0);
}

$defaultSource = BLOG_ROOT . '/storage/stats/visits.csv';
$defaultDatabase = BLOG_ROOT . '/storage/database/stats.sqlite';
$source = (string) ($opts['source'] ?? $args[0] ?? $defaultSource);
$database = (string) ($opts['database'] ?? $defaultDatabase);
$dryRun = isset($opts['dry-run']);
$skipDuplicates = !isset($opts['no-dedupe']);

try {
    $stats = $database === $defaultDatabase
        ? $app->stats()
        : new Stats(Database::connectStats($database), $app->config());

    $summary = $stats->importCsv($source, $dryRun, $skipDuplicates);

    line(($dryRun ? 'CSV stats dry run complete.' : 'CSV stats import complete.'));
    line('Source: ' . $source);
    line('Database: ' . $database);
    line('Rows read: ' . $summary['read']);
    line(($dryRun ? 'Rows that would import: ' : 'Rows imported: ') . $summary['imported']);
    line('Rows skipped as duplicates: ' . $summary['skipped']);
} catch (Throwable $error) {
    fail($error->getMessage());
}

function help(): void
{
    echo <<<TEXT
Import legacy TCMS CSV visit stats into the SQLite stats database.

Usage:
  php cli/import-stats-csv.php
  php cli/import-stats-csv.php storage/stats/visits.csv
  php cli/import-stats-csv.php --source=storage/stats/visits.csv --dry-run

Options:
  --source=/path/file.csv      CSV file to import. Defaults to storage/stats/visits.csv.
  --database=/path/stats.sqlite SQLite stats database. Defaults to storage/database/stats.sqlite.
  --dry-run                   Read and validate without writing rows.
  --no-dedupe                 Import rows even when request_id already exists.

The importer preserves the old hashed IP values and derives browser, OS, device,
and referrer host fields from the original CSV user agent and referrer columns.

TEXT;
}

/** @return array{0: array<int, string>, 1: array<string, mixed>} */
function parseArguments(array $argv): array
{
    $args = [];
    $opts = [];
    foreach ($argv as $arg) {
        if (str_starts_with($arg, '--')) {
            $option = substr($arg, 2);
            if (str_contains($option, '=')) {
                [$key, $value] = explode('=', $option, 2);
                $opts[$key] = $value;
            } else {
                $opts[$option] = true;
            }
            continue;
        }
        $args[] = $arg;
    }

    return [$args, $opts];
}

function line(string $message): void
{
    echo $message . PHP_EOL;
}

function fail(string $message): never
{
    fwrite(STDERR, $message . PHP_EOL);
    exit(1);
}
