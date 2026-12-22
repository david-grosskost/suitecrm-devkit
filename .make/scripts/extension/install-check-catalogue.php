<?php

// Adds the package of the extension under test, and those of the extensions it
// requires, to a copy of the catalogue of suitecrm-core's image: they are then
// installed by the image's own command (scripts/packages.php), as on an
// instance. A package takes the place of the image's version of the same
// extension.
//
// The required extensions are those Composer installed in vendor/: the latest
// release the constraint of composer.json accepts. Their packages are built
// the way suitecrm-core builds its catalogue.
//
// Prints the slugs to install, in order: the required extensions first. Run
// from the extension's root by make extension@install-check, after make
// package@build.
//
// @usage php install-check-catalogue.php <catalogue> <build.php of the devkit> <SuiteCRM version>

declare(strict_types=1);

/**
 * Stops with a message in French.
 */
function fail(string $message): never
{
    fwrite(STDERR, "extension@install-check : $message\n");
    exit(1);
}

/**
 * Reads a JSON file as an array.
 *
 * @return array<mixed>
 */
function readJson(string $file): array
{
    $data = is_file($file) ? json_decode((string) file_get_contents($file), true) : null;
    if (!is_array($data)) {
        fail("$file absent ou invalide");
    }

    return $data;
}

/**
 * The package built in an extension's folder, as an entry of the catalogue.
 *
 * @return array{slug: string, name: string, package: string, version: string, file: string, manifest: string, required: bool}
 */
function deposit(string $dir, string $package, string $catalogue): array
{
    $extension = readJson("$dir/extension.json");
    $slug = is_string($extension['slug'] ?? null) ? $extension['slug'] : fail("$dir/extension.json : slug absent");
    $release = is_file("$dir/.release-please-manifest.json") ? readJson("$dir/.release-please-manifest.json") : [];
    $version = is_string($release['.'] ?? null) ? $release['.'] : '0.0.0';
    $zip = "$dir/build/$slug-$version.zip";
    if (!is_file($zip)) {
        fail("paquet $zip absent");
    }

    foreach (glob("$catalogue/$slug-[0-9]*") ?: [] as $old) {
        unlink($old);
    }
    $manifest = "$slug-$version-manifest.php";
    if (!copy($zip, "$catalogue/" . basename($zip)) || !copy("phar://$zip/manifest.php", "$catalogue/$manifest")) {
        fail("paquet $zip impossible à copier dans le catalogue");
    }

    return [
        'slug' => $slug,
        'name' => is_string($extension['name'] ?? null) ? $extension['name'] : $slug,
        'package' => $package,
        'version' => $version,
        'file' => basename($zip),
        'manifest' => $manifest,
        'required' => false,
    ];
}

[, $catalogue, $build, $suitecrm] = array_pad($argv, 4, '');
$build = realpath($build);
if ($catalogue === '' || $build === false || $suitecrm === '') {
    fail('usage : install-check-catalogue.php <catalogue> <build.php> <version de SuiteCRM>');
}

// The extensions of vendor/, by package name.
$vendor = [];
$installed = is_file('vendor/composer/installed.json') ? readJson('vendor/composer/installed.json') : [];
foreach (is_array($installed['packages'] ?? null) ? $installed['packages'] : [] as $package) {
    if (is_array($package) && ($package['type'] ?? null) === 'suitecrm-extension' && is_string($package['name'] ?? null)) {
        $vendor[$package['name']] = is_array($package['require'] ?? null) ? $package['require'] : [];
    }
}

// Those the extension requires, themselves after what they require.
$ordered = [];
$visit = static function (array $requires) use (&$visit, &$ordered, $vendor): void {
    foreach (array_keys($requires) as $name) {
        if (isset($vendor[$name]) && !in_array($name, $ordered, true)) {
            $visit($vendor[$name]);
            $ordered[] = $name;
        }
    }
};
$composer = readJson('composer.json');
$visit(is_array($composer['require'] ?? null) ? $composer['require'] : []);

$entries = [];
foreach ($ordered as $name) {
    $output = [];
    $status = 0;
    exec(sprintf('cd %s && php %s %s 2>&1', escapeshellarg("vendor/$name"), escapeshellarg($build), escapeshellarg($suitecrm)), $output, $status);
    if ($status !== 0) {
        fail("paquet de $name non construit\n" . implode("\n", $output));
    }
    $entries[] = deposit("vendor/$name", $name, $catalogue);
}
$entries[] = deposit('.', is_string($composer['name'] ?? null) ? $composer['name'] : '?', $catalogue);

$index = [];
foreach (readJson("$catalogue/index.json") as $entry) {
    if (is_array($entry) && is_string($entry['slug'] ?? null)) {
        $index[$entry['slug']] = $entry;
    }
}
foreach ($entries as $entry) {
    // Installed with SuiteCRM itself when the core says so (french-locale…).
    $entry['required'] = ($index[$entry['slug']]['required'] ?? false) === true;
    $index[$entry['slug']] = $entry;
}
ksort($index);
file_put_contents("$catalogue/index.json", json_encode(array_values($index), JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR) . "\n");

foreach ($entries as $entry) {
    echo "{$entry['slug']} {$entry['version']}\n";
}
