<?php
declare(strict_types=1);

namespace NeonBlog;

use DateTimeImmutable;
use DateTimeZone;
use InvalidArgumentException;
use PDO;
use Throwable;

final class Stats
{
    private PDO $pdo;
    private Config $config;

    /** @var array<string, string> */
    private const TOP_FIELDS = [
        'ip' => 'ip_hash',
        'ip_hash' => 'ip_hash',
        'route' => 'route_type',
        'route_type' => 'route_type',
        'path' => 'path',
        'referrer' => 'referrer_host',
        'referrer_host' => 'referrer_host',
        'browser' => 'browser',
        'os' => 'os',
        'device' => 'device',
        'status' => 'status_code',
        'status_code' => 'status_code',
        'method' => 'method',
        'slug' => 'slug',
    ];

    public function __construct(PDO $pdo, Config $config)
    {
        $this->pdo = $pdo;
        $this->config = $config;
    }

    public function record(string $routeType, string $slug, int $statusCode): void
    {
        if (!$this->config->get('stats.enabled', true) || PHP_SAPI === 'cli') {
            return;
        }
        if (($_SERVER['REQUEST_METHOD'] ?? 'GET') !== 'GET') {
            return;
        }

        try {
            $requestUri = (string) ($_SERVER['REQUEST_URI'] ?? '/');
            $referrer = substr((string) ($_SERVER['HTTP_REFERER'] ?? ''), 0, 500);
            $userAgent = substr((string) ($_SERVER['HTTP_USER_AGENT'] ?? ''), 0, 500);
            $agent = $this->parseUserAgent($userAgent);

            $this->insertVisit([
                'recorded_at' => gmdate('Y-m-d H:i:s'),
                'local_date' => date('Y-m-d'),
                'local_time' => date('H:i:s'),
                'request_id' => bin2hex(random_bytes(6)),
                'ip_hash' => $this->ipHash($this->clientIp()),
                'method' => substr((string) ($_SERVER['REQUEST_METHOD'] ?? 'GET'), 0, 16),
                'path' => substr((string) (parse_url($requestUri, PHP_URL_PATH) ?: '/'), 0, 500),
                'route_type' => substr($routeType, 0, 80),
                'slug' => substr($slug, 0, 180),
                'query' => substr((string) (parse_url($requestUri, PHP_URL_QUERY) ?: ''), 0, 500),
                'referrer' => $referrer,
                'referrer_host' => $this->hostFromUrl($referrer),
                'user_agent' => $userAgent,
                'browser' => $agent['browser'],
                'browser_version' => $agent['browser_version'],
                'os' => $agent['os'],
                'os_version' => $agent['os_version'],
                'device' => $agent['device'],
                'status_code' => $statusCode,
            ]);
        } catch (Throwable) {
            // Stats should never be the reason a page fails to render.
        }
    }

    /** @return array{read: int, imported: int, skipped: int} */
    public function importCsv(string $path, bool $dryRun = false, bool $skipDuplicates = true): array
    {
        if (!is_file($path)) {
            throw new InvalidArgumentException('Stats CSV not found: ' . $path);
        }

        $handle = fopen($path, 'rb');
        if (!$handle) {
            throw new InvalidArgumentException('Unable to read stats CSV: ' . $path);
        }

        $header = fgetcsv($handle, null, ',', '"', '') ?: [];
        $header = array_map(static fn (mixed $value): string => trim((string) $value), $header);
        if ($header === []) {
            fclose($handle);
            throw new InvalidArgumentException('Stats CSV does not have a header row: ' . $path);
        }

        $summary = [
            'read' => 0,
            'imported' => 0,
            'skipped' => 0,
        ];

        if (!$dryRun) {
            $this->pdo->beginTransaction();
        }

        try {
            while (($row = fgetcsv($handle, null, ',', '"', '')) !== false) {
                if ($row === [] || $row === [null]) {
                    continue;
                }
                $record = $this->combineCsvRow($header, $row);
                $summary['read']++;

                $requestId = trim((string) ($record['request_id'] ?? ''));
                if ($requestId === '') {
                    $requestId = 'legacy-' . substr(hash('sha256', implode("\x1f", array_map('strval', $row))), 0, 24);
                }
                if ($skipDuplicates && $this->visitExists($requestId)) {
                    $summary['skipped']++;
                    continue;
                }

                $localDate = $this->normalizeCsvDate((string) ($record['date'] ?? ''));
                $localTime = $this->normalizeCsvTime((string) ($record['time'] ?? ''));
                $referrer = substr((string) ($record['referrer'] ?? ''), 0, 500);
                $userAgent = substr((string) ($record['user_agent'] ?? ''), 0, 500);
                $agent = $this->parseUserAgent($userAgent);
                $method = strtoupper(trim((string) ($record['method'] ?? 'GET'))) ?: 'GET';
                $pathValue = trim((string) ($record['path'] ?? '')) ?: '/';
                $statusCode = (int) ($record['status_code'] ?? 200);
                if ($statusCode < 100) {
                    $statusCode = 200;
                }

                if (!$dryRun) {
                    $this->insertVisit([
                        'recorded_at' => $this->recordedAtFromLocal($localDate, $localTime),
                        'local_date' => $localDate,
                        'local_time' => $localTime,
                        'request_id' => $requestId,
                        'ip_hash' => substr((string) ($record['ip_hash'] ?? ''), 0, 128),
                        'method' => substr($method, 0, 16),
                        'path' => substr($pathValue, 0, 500),
                        'route_type' => substr((string) ($record['route_type'] ?? ''), 0, 80),
                        'slug' => substr((string) ($record['slug'] ?? ''), 0, 180),
                        'query' => substr((string) ($record['query'] ?? ''), 0, 500),
                        'referrer' => $referrer,
                        'referrer_host' => $this->hostFromUrl($referrer),
                        'user_agent' => $userAgent,
                        'browser' => $agent['browser'],
                        'browser_version' => $agent['browser_version'],
                        'os' => $agent['os'],
                        'os_version' => $agent['os_version'],
                        'device' => $agent['device'],
                        'status_code' => $statusCode,
                    ]);
                }
                $summary['imported']++;
            }

            if (!$dryRun) {
                $this->pdo->commit();
            }
        } catch (Throwable $error) {
            if (!$dryRun && $this->pdo->inTransaction()) {
                $this->pdo->rollBack();
            }
            throw $error;
        } finally {
            fclose($handle);
        }

        return $summary;
    }

    /** @return array<string, mixed> */
    public function summary(?int $days = null): array
    {
        [$where, $params] = $this->whereForDays($days);

        return [
            'visits' => $this->count('SELECT COUNT(*) FROM visits' . $where, $params),
            'unique_ips' => $this->count('SELECT COUNT(DISTINCT ip_hash) FROM visits' . $where, $params),
            'routes' => $this->top('route', 10, $days),
            'top_paths' => $this->top('path', 10, $days),
            'browsers' => $this->top('browser', 10, $days),
            'oses' => $this->top('os', 10, $days),
            'devices' => $this->top('device', 10, $days),
            'referrers' => $this->top('referrer', 10, $days),
            'statuses' => $this->top('status', 10, $days),
        ];
    }

    /** @return array<int, array{date: string, visits: int, unique_ips: int}> */
    public function daily(int $days = 7): array
    {
        $days = max(1, min(366, $days));
        $start = $this->startDateForDays($days);
        $rows = [];
        for ($i = 0; $i < $days; $i++) {
            $date = (new DateTimeImmutable($start))->modify('+' . $i . ' days')->format('Y-m-d');
            $rows[$date] = [
                'date' => $date,
                'visits' => 0,
                'unique_ips' => 0,
            ];
        }

        $statement = $this->pdo->prepare(
            'SELECT local_date, COUNT(*) AS visits, COUNT(DISTINCT ip_hash) AS unique_ips
             FROM visits
             WHERE local_date >= :start
             GROUP BY local_date
             ORDER BY local_date ASC'
        );
        $statement->execute(['start' => $start]);
        foreach ($statement->fetchAll() as $row) {
            $date = (string) ($row['local_date'] ?? '');
            if (isset($rows[$date])) {
                $rows[$date]['visits'] = (int) $row['visits'];
                $rows[$date]['unique_ips'] = (int) $row['unique_ips'];
            }
        }

        return array_values($rows);
    }

    /** @param array<string, mixed> $filters @return array<int, array<string, mixed>> */
    public function search(array $filters): array
    {
        $conditions = [];
        $params = [];

        $days = isset($filters['days']) ? (int) $filters['days'] : null;
        if ($days !== null && $days > 0) {
            $conditions[] = 'local_date >= :start_date';
            $params['start_date'] = $this->startDateForDays($days);
        }

        if (!empty($filters['ip'])) {
            $conditions[] = 'ip_hash = :ip_hash_from_ip';
            $params['ip_hash_from_ip'] = $this->ipHash(trim((string) $filters['ip']));
        }
        if (!empty($filters['ip-hash'])) {
            $conditions[] = 'ip_hash = :ip_hash';
            $params['ip_hash'] = trim((string) $filters['ip-hash']);
        }
        if (!empty($filters['request-id'])) {
            $conditions[] = 'request_id = :request_id';
            $params['request_id'] = trim((string) $filters['request-id']);
        }
        if (!empty($filters['status'])) {
            $conditions[] = 'status_code = :status_code';
            $params['status_code'] = (int) $filters['status'];
        }

        $likeFilters = [
            'os' => 'os',
            'browser' => 'browser',
            'path' => 'path',
            'route' => 'route_type',
            'route_type' => 'route_type',
            'slug' => 'slug',
            'method' => 'method',
            'referrer' => 'referrer',
            'query' => 'query',
            'agent' => 'user_agent',
            'user-agent' => 'user_agent',
            'device' => 'device',
        ];
        foreach ($likeFilters as $option => $column) {
            if (!empty($filters[$option])) {
                $key = 'like_' . str_replace('-', '_', $option);
                $conditions[] = $column . ' LIKE :' . $key;
                $params[$key] = '%' . trim((string) $filters[$option]) . '%';
            }
        }

        $term = trim((string) ($filters['q'] ?? $filters['term'] ?? $filters['search'] ?? ''));
        if ($term !== '') {
            $searchable = [
                'request_id',
                'ip_hash',
                'method',
                'path',
                'route_type',
                'slug',
                'query',
                'referrer',
                'referrer_host',
                'user_agent',
                'browser',
                'browser_version',
                'os',
                'os_version',
                'device',
                'CAST(status_code AS TEXT)',
            ];
            $parts = [];
            foreach ($searchable as $index => $column) {
                $key = 'term_' . $index;
                $parts[] = $column . ' LIKE :' . $key;
                $params[$key] = '%' . $term . '%';
            }
            $conditions[] = '(' . implode(' OR ', $parts) . ')';
        }

        $where = $conditions === [] ? '' : ' WHERE ' . implode(' AND ', $conditions);
        $limit = max(1, min(500, (int) ($filters['limit'] ?? 50)));
        $statement = $this->pdo->prepare(
            'SELECT *
             FROM visits' . $where . '
             ORDER BY recorded_at DESC, id DESC
             LIMIT ' . $limit
        );
        $statement->execute($params);

        return $statement->fetchAll();
    }

    /** @return array<string, int> */
    public function top(string $field, int $limit = 20, ?int $days = null): array
    {
        $field = str_replace('-', '_', mb_strtolower($field));
        $column = self::TOP_FIELDS[$field] ?? null;
        if ($column === null) {
            throw new InvalidArgumentException('Unknown stats field "' . $field . '".');
        }

        [$where, $params] = $this->whereForDays($days, [$column . ' <> ""']);
        $limit = max(1, min(100, $limit));
        $statement = $this->pdo->prepare(
            'SELECT ' . $column . ' AS label, COUNT(*) AS count
             FROM visits' . $where . '
             GROUP BY ' . $column . '
             ORDER BY count DESC, label ASC
             LIMIT ' . $limit
        );
        $statement->execute($params);

        $items = [];
        foreach ($statement->fetchAll() as $row) {
            $items[(string) $row['label']] = (int) $row['count'];
        }

        return $items;
    }

    /** @param array<string, mixed> $params */
    private function count(string $sql, array $params = []): int
    {
        $statement = $this->pdo->prepare($sql);
        $statement->execute($params);

        return (int) $statement->fetchColumn();
    }

    /** @param array<string, mixed> $data */
    private function insertVisit(array $data): void
    {
        $statement = $this->pdo->prepare(
            'INSERT INTO visits
                (recorded_at, local_date, local_time, request_id, ip_hash, method, path, route_type, slug,
                 query, referrer, referrer_host, user_agent, browser, browser_version, os, os_version, device, status_code)
             VALUES
                (:recorded_at, :local_date, :local_time, :request_id, :ip_hash, :method, :path, :route_type, :slug,
                 :query, :referrer, :referrer_host, :user_agent, :browser, :browser_version, :os, :os_version, :device, :status_code)'
        );
        $statement->execute($data);
    }

    private function visitExists(string $requestId): bool
    {
        $statement = $this->pdo->prepare('SELECT 1 FROM visits WHERE request_id = :request_id LIMIT 1');
        $statement->execute(['request_id' => $requestId]);

        return $statement->fetchColumn() !== false;
    }

    /** @param array<int, string> $header @param array<int, mixed> $row @return array<string, mixed> */
    private function combineCsvRow(array $header, array $row): array
    {
        $record = [];
        foreach ($header as $index => $name) {
            if ($name !== '') {
                $record[$name] = $row[$index] ?? '';
            }
        }

        return $record;
    }

    /** @param array<int, string> $extraConditions @return array{0: string, 1: array<string, mixed>} */
    private function whereForDays(?int $days, array $extraConditions = []): array
    {
        $conditions = $extraConditions;
        $params = [];
        if ($days !== null && $days > 0) {
            $conditions[] = 'local_date >= :start_date';
            $params['start_date'] = $this->startDateForDays($days);
        }

        return [
            $conditions === [] ? '' : ' WHERE ' . implode(' AND ', $conditions),
            $params,
        ];
    }

    private function startDateForDays(int $days): string
    {
        $days = max(1, min(366, $days));

        return (new DateTimeImmutable('today'))->modify('-' . ($days - 1) . ' days')->format('Y-m-d');
    }

    private function normalizeCsvDate(string $date): string
    {
        $date = trim($date);
        if (preg_match('/^\d{4}-\d{2}-\d{2}$/', $date)) {
            return $date;
        }

        $timestamp = strtotime($date);
        return $timestamp === false ? date('Y-m-d') : date('Y-m-d', $timestamp);
    }

    private function normalizeCsvTime(string $time): string
    {
        $time = trim($time);
        if (preg_match('/^(\d{1,2}):(\d{2})(?::(\d{2}))?$/', $time, $matches)) {
            return sprintf('%02d:%02d:%02d', (int) $matches[1], (int) $matches[2], (int) ($matches[3] ?? 0));
        }

        return '00:00:00';
    }

    private function recordedAtFromLocal(string $date, string $time): string
    {
        $timezone = new DateTimeZone(date_default_timezone_get());
        $dateTime = DateTimeImmutable::createFromFormat('!Y-m-d H:i:s', $date . ' ' . $time, $timezone);
        if (!$dateTime) {
            return gmdate('Y-m-d H:i:s');
        }

        return $dateTime->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
    }

    private function ipHash(string $ip): string
    {
        $salt = (string) $this->config->get('stats.hash_salt', 'change-me');

        return hash_hmac('sha256', $ip, $salt);
    }

    private function clientIp(): string
    {
        return trim((string) ($_SERVER['REMOTE_ADDR'] ?? 'cli')) ?: 'cli';
    }

    private function hostFromUrl(string $url): string
    {
        $host = parse_url($url, PHP_URL_HOST);

        return is_string($host) ? strtolower($host) : '';
    }

    /** @return array{browser: string, browser_version: string, os: string, os_version: string, device: string} */
    private function parseUserAgent(string $userAgent): array
    {
        $browser = 'Unknown';
        $browserVersion = '';
        $os = 'Unknown';
        $osVersion = '';
        $device = $userAgent === '' ? 'Unknown' : 'Desktop';

        if (preg_match('/(googlebot|bingbot|duckduckbot|slurp|baiduspider|yandexbot|crawler|spider|bot|preview)/i', $userAgent, $matches)) {
            $browser = ucfirst(strtolower($matches[1]));
            $device = 'Bot';
        } elseif (preg_match('/(?:Edg|Edge)\/([0-9.]+)/', $userAgent, $matches)) {
            $browser = 'Edge';
            $browserVersion = $matches[1];
        } elseif (preg_match('/(?:OPR|Opera)\/([0-9.]+)/', $userAgent, $matches)) {
            $browser = 'Opera';
            $browserVersion = $matches[1];
        } elseif (preg_match('/(?:Chrome|CriOS)\/([0-9.]+)/', $userAgent, $matches)) {
            $browser = 'Chrome';
            $browserVersion = $matches[1];
        } elseif (preg_match('/(?:Firefox|FxiOS)\/([0-9.]+)/', $userAgent, $matches)) {
            $browser = 'Firefox';
            $browserVersion = $matches[1];
        } elseif (preg_match('/Version\/([0-9.]+).*Safari\//', $userAgent, $matches)) {
            $browser = 'Safari';
            $browserVersion = $matches[1];
        } elseif (preg_match('/MSIE\s([0-9.]+)/', $userAgent, $matches) || preg_match('/Trident\/.*rv:([0-9.]+)/', $userAgent, $matches)) {
            $browser = 'Internet Explorer';
            $browserVersion = $matches[1];
        } elseif (preg_match('/curl\/([0-9.]+)/i', $userAgent, $matches)) {
            $browser = 'curl';
            $browserVersion = $matches[1];
        } elseif (preg_match('/Wget\/([0-9.]+)/i', $userAgent, $matches)) {
            $browser = 'Wget';
            $browserVersion = $matches[1];
        }

        if (preg_match('/Windows NT ([0-9.]+)/', $userAgent, $matches)) {
            $os = 'Windows';
            $osVersion = 'NT ' . $matches[1];
        } elseif (preg_match('/Android\s+([0-9.]+)/', $userAgent, $matches)) {
            $os = 'Android';
            $osVersion = $matches[1];
        } elseif (preg_match('/iPhone OS\s+([0-9_]+)/', $userAgent, $matches)) {
            $os = 'iOS';
            $osVersion = str_replace('_', '.', $matches[1]);
        } elseif (preg_match('/CPU OS\s+([0-9_]+)/', $userAgent, $matches)) {
            $os = 'iPadOS';
            $osVersion = str_replace('_', '.', $matches[1]);
        } elseif (preg_match('/Mac OS X\s+([0-9_]+)/', $userAgent, $matches)) {
            $os = 'macOS';
            $osVersion = str_replace('_', '.', $matches[1]);
        } elseif (preg_match('/CrOS\s+[^\s]+\s+([0-9.]+)/', $userAgent, $matches)) {
            $os = 'Chrome OS';
            $osVersion = $matches[1];
        } elseif (str_contains($userAgent, 'Linux')) {
            $os = 'Linux';
        }

        if ($device !== 'Bot') {
            if (preg_match('/iPad|Tablet/i', $userAgent)) {
                $device = 'Tablet';
            } elseif (preg_match('/Mobile|iPhone|Android/i', $userAgent)) {
                $device = 'Mobile';
            }
        }

        return [
            'browser' => substr($browser, 0, 80),
            'browser_version' => substr($browserVersion, 0, 40),
            'os' => substr($os, 0, 80),
            'os_version' => substr($osVersion, 0, 40),
            'device' => substr($device, 0, 40),
        ];
    }
}
