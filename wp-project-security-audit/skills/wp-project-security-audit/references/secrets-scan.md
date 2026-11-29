# Secrets Scan

Phase 2 sweep over tracked files and git history. The component skills cover secrets inside one component's code (plugin `references/security-checklist.md` §9); this sweep covers the whole repository, its history, and the files that are not code at all.

**Masking is not optional.** A secrets finding written out in full is a second leak. Every secret in notes, section files and the report is recorded as: **key or variable name, `file:line`, and the first 4 characters of the value**, followed by `…`. Nothing more, even in scratch files.

---

## 1. What to look for

| Class | Patterns (starting points) | Public or secret? |
|---|---|---|
| Cloud and platform keys | `AKIA[0-9A-Z]{16}`, `ASIA[0-9A-Z]{16}`, `AIza[0-9A-Za-z_-]{35}`, `xox[baprs]-`, `ghp_`, `gho_`, `glpat-`, `sk_live_`, `rk_live_` | secret |
| Private keys | `-----BEGIN (RSA \|EC \|OPENSSH \|DSA )?PRIVATE KEY-----` | secret |
| Database and SMTP credentials | `DB_PASSWORD`, `SMTP_PASS`, `mysql://user:pass@`, `define( 'DB_` in files other than an intentional sample | secret |
| WordPress keys and salts | `AUTH_KEY`, `SECURE_AUTH_KEY`, `LOGGED_IN_KEY`, `NONCE_KEY` and the `*_SALT` set with real values | secret |
| Credentials in URLs | `https?://[^/ :]+:[^@ ]+@` | secret |
| Licence keys | `license_key`, `licence`, `LICENSE_KEY`, vendor-specific constants | secret (licensed to the owner; leaking it lets others download updates) |
| Generic assignments | `(password\|passwd\|secret\|token\|api_key\|apikey)\s*[:=]\s*['"][^'"]{8,}` | review each |
| Public identifiers | Analytics measurement IDs, map API keys restricted by referrer, reCAPTCHA site keys, publishable payment keys (`pk_live_`), form or marketing-automation account IDs | **public by design**: not a finding, unless the key is unrestricted (then Low, with the restriction as fix) |

Distinguish before rating: a publishable key in front-end JS is expected; the matching secret key anywhere in the repo is a finding. When unsure whether a key is restricted, record it as an open question for production, not as a leak.

## 2. Tracked files and git history

Run the plugin skill's secrets script. It holds one pattern list for every class in §1, scans tracked files and the whole git history (removed lines included), and writes locations and masked values only:

```bash
bash <wp-plugin-code-audit skill directory>/scripts/find-secrets.sh /path/to/project "$OUT/secrets"
```

- `secrets.tsv`: mode (tree or history), class, `file:line` or `commit:file`, key name, masked value (first 4 characters and `…`). Public identifiers are their own class, `public-id`.
- `sensitive-files.txt`: sensitive file names tracked now or only in history (keys and certificates, `.env*`, `wp-config.php`, `credentials.json`, `.htpasswd`, `auth.json`, `.npmrc`, dumps and backups). Names only; never open them.
- `--rev-range <a>..<b>` limits history to a range; `--tree` or `--history` runs one mode.
- With `gitleaks` on the machine, the script adds its redacted report as `gitleaks-redacted.json`. Its hits are candidates for the same classification. Install nothing into the project.

Open each candidate line yourself to classify it (§1: secret or public), and write only the masked form. A secret removed from the working tree is still in history, and still valid until rotated. `auth.json` (Composer credentials) and `.npmrc` with `_authToken` are common and easy to miss.

## 4. Database dumps and archives

Identify, never read. The local artifact rule (`inventory.md` §11) decides which dumps and archives count: `inventory.json` → `project.local_artifact_candidates` lists those tracked in git, in git history (history counts as tracked, as for every secret), or present on production. For each candidate:

- Record the path, size, tracked or history status, and whether it reaches the webroot.
- Do not open, grep, `head` or import it. It holds user records, hashed passwords, emails, and often plaintext API keys in options.
- A tracked dump, or one in git history: **High** (everyone with repository access has the user table); **Critical** when the repository is public or the dump is served from the webroot.
- A dump present on production: **High**, **Critical** when it is served.

Untracked local dumps are out of scope and are not mentioned in the report.

Archives (`*.zip`, `*.tar.gz`) of plugins or themes may contain licence keys in their config: list the candidate ones (tracked or on production), and open only when the owner asks.

## 5. Rating

| Situation | Rating |
|---|---|
| Live secret in a public repository, or served from the webroot | Critical |
| Live secret in a private repository or in history | High (everyone with repository access, every clone, every CI runner) |
| Secret for a non-production system, or already rotated (owner confirms) | Low, with the owner's answer as the rationale |
| Public identifier | not a finding; list under "checked and clean" |

**Fix line:** rotate first, then remove. Removing a secret from the working tree does not revoke it; rewriting history does not reach existing clones. Move the value to environment configuration or the host's secret store. For history, recommend rotation over rewriting unless the owner asks for a rewrite.

## 6. Section file rules

The secrets scanner's section file (`subagent-briefs.md`) contains only masked values, key names, `file:line` and commit short hashes. The orchestrator checks this before merging: a section file with an unmasked value is rewritten, not merged.
