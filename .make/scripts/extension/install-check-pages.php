<?php

// Opens the pages of the installation check of an extension
// (install-check.sh), inside the app container, over HTTP, as a browser
// behind the reverse proxy would: the login page and the calls that fill it
// (it is a static file: alone, it answers 200 whatever is broken), then,
// signed in as the administrator, legacy screens and the pages given.
//
// Every page is tried, so that all the problems show at once. Exits 1 if one
// of them does not answer HTTP 200.
//
// @usage APP_HOST=… ADMIN_USER=… ADMIN_PASSWORD=… php install-check-pages.php [path …]

declare(strict_types=1);

final class Browser
{
    /** @var array<string, string> */
    private array $cookies = [];

    /** @var list<string> */
    public array $problems = [];

    public function __construct(private readonly string $host)
    {
    }

    /**
     * Opens a page, prints its line and notes its problem, if any.
     *
     * @param array<string, string>|null $json Sent by POST
     */
    public function open(string $label, string $path, ?array $json = null): string
    {
        $headers = ["Host: {$this->host}", 'X-Forwarded-Proto: https', 'Accept: application/json, text/html'];
        if ($this->cookies !== []) {
            $pairs = [];
            foreach ($this->cookies as $name => $value) {
                $pairs[] = "$name=$value";
            }
            $headers[] = 'Cookie: ' . implode('; ', $pairs);
        }
        if (isset($this->cookies['XSRF-TOKEN'])) {
            $headers[] = 'X-XSRF-TOKEN: ' . urldecode($this->cookies['XSRF-TOKEN']);
        }

        $location = '';
        $curl = curl_init("http://127.0.0.1$path");
        if ($json !== null) {
            $headers[] = 'Content-Type: application/json';
            curl_setopt($curl, CURLOPT_POSTFIELDS, json_encode($json, JSON_THROW_ON_ERROR));
        }
        curl_setopt_array($curl, [
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_TIMEOUT => 120,
            CURLOPT_HTTPHEADER => $headers,
            CURLOPT_HEADERFUNCTION => function (CurlHandle $curl, string $line) use (&$location): int {
                if (preg_match('/^set-cookie:\s*([^=]+)=([^;\r\n]*)/i', $line, $cookie) === 1) {
                    $this->cookies[$cookie[1]] = $cookie[2];
                } elseif (preg_match('/^location:\s*(\S+)/i', $line, $target) === 1) {
                    $location = $target[1];
                }

                return strlen($line);
            },
        ]);
        $body = curl_exec($curl);
        $body = is_string($body) ? $body : '';
        $status = curl_getinfo($curl, CURLINFO_RESPONSE_CODE);

        $problem = match (true) {
            $status === 0 => 'pas de réponse (' . curl_error($curl) . ')',
            $location !== '' => "HTTP $status, redirigée vers $location",
            $status !== 200 => "HTTP $status",
            trim($body) === '' => 'page vide',
            preg_match('/(?:Fatal|Parse) error:.{0,300}? on line/s', $body, $error) === 1 => 'erreur PHP dans la page : ' . strip_tags($error[0]),
            default => null,
        };
        printf("  %s %s : %s (%s)\n", $problem === null ? '✔' : '✘', $label, $problem ?? "HTTP $status", $path);
        if ($problem !== null) {
            $this->problems[] = "$label : $problem";
        }

        return $body;
    }
}

$user = (string) getenv('ADMIN_USER');
$browser = new Browser((string) getenv('APP_HOST'));

$browser->open('Page de connexion', '/');
$browser->open('Configuration de l’interface', '/api/app-metadata/app');
$browser->open('Libellés français', '/api/app-strings/fr_FR');
$browser->open('Listes déroulantes françaises', '/api/app-list-strings/fr_FR');

$browser->open('Connexion de l’administrateur', '/login', ['username' => $user, 'password' => (string) getenv('ADMIN_PASSWORD')]);
$session = json_decode($browser->open('Session ouverte', '/session-status'), true);
if (!is_array($session) || ($session['active'] ?? false) !== true) {
    echo "  ✘ L’administrateur n’est pas connecté : les pages suivantes ne prouvent rien.\n";
    $browser->problems[] = 'administrateur non connecté';
}

$browser->open('Comptes, écran SuiteCRM 8', '/api/module-metadata/accounts');
$browser->open('Comptes, liste (historique)', '/legacy/index.php?module=Accounts&action=index');
$browser->open('Administration', '/legacy/index.php?module=Administration&action=index');
foreach (array_slice($argv, 1) as $path) {
    $browser->open('Page de l’extension', $path);
}

exit($browser->problems === [] ? 0 : 1);
