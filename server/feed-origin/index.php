<?php
declare(strict_types=1);

// ISPConfig provisions a private sibling of the docroot within open_basedir.
const PRIVATE_DIR = __DIR__ . '/../../private/block-the-junk-screening';
const MAX_AGE = 172800;
const WINDOW = 2592000;
const MAX_BODY = 6291456;

function fail(int $status, string $message): never
{
    http_response_code($status);
    header('Cache-Control: no-store');
    header('Content-Type: application/json');
    echo json_encode(['error' => $message], JSON_THROW_ON_ERROR);
    exit;
}

function readJson(string $file, int $limit): string
{
    $data = @file_get_contents($file, false, null, 0, $limit + 1);
    if ($data === false || strlen($data) > $limit) {
        fail(503, 'Screening data is unavailable.');
    }
    return $data;
}

function decode(string $data, int $errorStatus): array
{
    $value = json_decode($data, true, 12);
    if (!is_array($value) || json_last_error() !== JSON_ERROR_NONE) {
        fail($errorStatus, 'Invalid screening data.');
    }
    return $value;
}

function validPhone(mixed $value): bool
{
    return is_string($value) && preg_match('/^\+1[2-9]\d{2}[2-9]\d{6}$/D', $value) === 1;
}

function publish(string $path, string $data, int $now): void
{
    $feed = decode($data, 400);
    $generated = $feed['generated_at'] ?? null;
    $rows = $feed['rows'] ?? null;
    if (!is_int($generated) || $generated <= $now - MAX_AGE || $generated > $now + 60 ||
        !is_array($rows) || !array_is_list($rows) || count($rows) > 100000) {
        fail(400, 'Invalid feed revision.');
    }
    // Each source's snapshot end lets clients cap their cache at the earliest source's
    // freshness window. Stale sources are omitted by the compiler; a present field is
    // never beyond the compile-time 48-hour snapshot window.
    foreach (['fcc_until', 'ftc_until'] as $field) {
        $value = $feed[$field] ?? null;
        if ($value === null) {
            continue;
        }
        if (!is_int($value) || $value <= 0 || $value > $generated + MAX_AGE) {
            fail(400, 'Invalid feed revision.');
        }
    }

    $previousNumber = '';
    foreach ($rows as $row) {
        if (!is_array($row) || !array_is_list($row) || count($row) !== 5) {
            fail(400, 'Invalid feed row.');
        }
        [$number, $fcc, $ftc, $fccUntil, $ftcUntil] = $row;
        if (!validPhone($number) || strcmp($number, $previousNumber) <= 0 ||
            !is_int($fcc) || $fcc < 0 || $fcc > 10000000 ||
            !is_int($ftc) || $ftc < 0 || $ftc > 10000000 || $fcc + $ftc < 2 ||
            !validExpiry($fcc, $fccUntil, $generated) || !validExpiry($ftc, $ftcUntil, $generated)) {
            fail(400, 'Invalid feed row.');
        }
        $previousNumber = $number;
    }

    $lock = @fopen(PRIVATE_DIR . '/publish.lock', 'c');
    if ($lock === false || !flock($lock, LOCK_EX)) {
        fail(503, 'Feed could not be locked.');
    }
    if (is_file($path)) {
        $active = decode(readJson($path, MAX_BODY), 503);
        if ($active['generated_at'] >= $generated) {
            if ($active === $feed) {
                echo json_encode(['accepted' => count($rows)], JSON_THROW_ON_ERROR);
                return;
            }
            fail(409, 'A feed with this revision or newer is active.');
        }
        unset($active);
    }

    $temporary = tempnam(PRIVATE_DIR, 'feed-');
    if ($temporary === false) {
        fail(503, 'Feed could not be staged.');
    }
    if (@file_put_contents($temporary, $data) !== strlen($data) || !@rename($temporary, $path)) {
        @unlink($temporary);
        fail(503, 'Feed could not be installed.');
    }
    echo json_encode(['accepted' => count($rows)], JSON_THROW_ON_ERROR);
}

function validExpiry(int $count, mixed $expiry, int $generated): bool
{
    return is_int($expiry) &&
        ($count === 0 ? $expiry === 0 : $expiry > $generated && $expiry <= $generated + MAX_AGE);
}

function render(string $path, array $request, int $now): void
{
    $mode = $request['mode'] ?? null;
    $excluded = $request['excluded'] ?? null;
    $community = $request['community'] ?? null;
    if (($mode !== 'labels' && $mode !== 'csv') || !is_array($excluded) || !array_is_list($excluded) ||
        !is_array($community) || !array_is_list($community)) {
        fail(400, 'Invalid screening request.');
    }
    $feed = decode(readJson($path, MAX_BODY), 503);
    if ($feed['generated_at'] <= $now - MAX_AGE) {
        fail(503, 'Screening feed has expired.');
    }

    $excluded = array_fill_keys($excluded, true);
    $rows = [];
    // Labels stay fresh for the earlier of the 6 h cap and the 48 h snapshot
    // window (each source's own snapshot end), which may be less than 1 h away.
    // Legacy feeds without per-source ends cap at the compile time + 48 h. Rows
    // are already filtered to their own 30-day window, so per-row expiry is not
    // a second cap.
    $cap = null;
    foreach (['fcc_until', 'ftc_until'] as $field) {
        $value = $feed[$field] ?? null;
        // Ignore a source end that has already passed, the same way the Worker
        // fallback drops it from its query; only a future end can cap the window.
        if (is_int($value) && $value > $now) {
            $cap = $cap === null ? $value : min($cap, $value);
        }
    }
    if ($cap === null) {
        $cap = $feed['generated_at'] + MAX_AGE;
    }
    $expires = min($now + 21600, $cap);
    foreach ($feed['rows'] as [$number, $fcc, $ftc, $fccUntil, $ftcUntil]) {
        if (isset($excluded[$number])) {
            continue;
        }
        $fcc = $fccUntil > $now ? $fcc : 0;
        $ftc = $ftcUntil > $now ? $ftc : 0;
        if ($fcc + $ftc < 2) {
            continue;
        }
        $rows[$number] = [0, 0, $fcc, $ftc];
    }
    foreach ($community as $row) {
        $number = $row[0];
        if (isset($excluded[$number])) {
            continue;
        }
        if ($mode === 'labels') {
            if ($row[1] + WINDOW > $now) {
                $rows[$number] ??= [0, 0, 0, 0];
            }
        } else {
            $rows[$number] ??= [0, 0, 0, 0];
            $rows[$number][0] = $row[1];
            $rows[$number][1] = $row[2];
        }
    }
    ksort($rows, SORT_STRING);
    header('X-Screening-Max-Age: ' . min(300, max(0, $expires - $now)));
    if ($mode === 'labels') {
        header('Content-Type: application/json');
        echo json_encode(['numbers' => array_keys($rows), 'expires_at' => $expires], JSON_THROW_ON_ERROR);
        return;
    }

    header('Content-Type: text/csv; charset=utf-8');
    echo "phone_number,community_report_count,community_distinct_installations,fcc_report_count,ftc_report_count\n";
    foreach ($rows as $number => $counts) {
        echo $number . ',' . implode(',', $counts) . "\n";
    }
}

header('Cache-Control: private, no-store');
header('X-Content-Type-Options: nosniff');
header('X-Robots-Tag: noindex');
if (($_SERVER['REQUEST_METHOD'] ?? '') !== 'POST') {
    fail(405, 'Method not allowed.');
}
$config = decode(readJson(PRIVATE_DIR . '/credentials.json', 4096), 503);
$read = $config['read_key'] ?? '';
$write = $config['publish_key'] ?? '';
if (!is_string($read) || !is_string($write) || strlen($read) < 32 || strlen($write) < 32 || hash_equals($read, $write)) {
    fail(503, 'Screening origin is unavailable.');
}
$key = $_SERVER['HTTP_X_SCREENING_KEY'] ?? '';
$now = time();
$path = PRIVATE_DIR . '/feed.json';
if (hash_equals($write, $key)) {
    header('Content-Type: application/json');
    publish($path, readJson('php://input', MAX_BODY), $now);
} elseif (hash_equals($read, $key)) {
    render($path, decode(readJson('php://input', MAX_BODY), 400), $now);
} else {
    fail(401, 'Unauthorized.');
}
