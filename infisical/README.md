# infisical

Self-hosted secrets manager. Exposed at `https://v0u1t.bnitturi.com` via Cloudflare tunnel.

## Services

| Service (compose) | Image | Purpose |
|---|---|---|
| `infisical` | `infisical/infisical` | Web UI + API on port 8080 |
| `redis`     | `redis:7-alpine` | Queue and cache backend |

PostgreSQL is the `infisical` database in the **`sl-db`** container (gmailit stack), reached over the external `shared-db` Docker network. `sl-db` must be running before infisical starts.

It used to be on Neon. Don't move it back: infisical polls its job queue constantly, which exhausts the free tier.

## Secrets

Single sops-encrypted file: `infisical.env`. Contents:

| Key | Encrypted | Notes |
|---|---|---|
| `DB_CONNECTION_URI` | yes | Postgres connection string, host `sl-db:5432`, database `infisical` |
| `REDIS_URL`         | yes | `redis://infisical-redis:6379` |
| `ENCRYPTION_KEY`    | yes | 32-char hex — encrypts stored secrets |
| `AUTH_SECRET`       | yes | 32-char hex — signs session JWTs |
| `SITE_URL`          | no  | Plain via `.sops.yaml` (`unencrypted_regex`) |

Variable names stay readable in git; values are AES-encrypted. Safe to commit.

Edit with `make edit`.

## Operations

```bash
make up        # sops exec-env infisical.env 'docker compose up -d'
make down      # docker compose down
make restart   # down + up
make edit      # sops edit infisical.env
make backup    # dump the database now
make install-cron  # nightly dump at 02:30 UTC
```

**Always go through `make up`.** A direct `docker compose up -d` starts the containers with empty env vars and infisical aborts at startup with `AUTH_SECRET: undefined`.

## Upgrade

```bash
docker compose pull
make restart
```

## Status

```bash
docker compose ps
docker compose logs infisical
docker compose logs redis
```

## Data

- `~/container-data/infisical/redis` — Redis persistence (AOF/RDB)

Application data lives in `sl-db`, on this host, so it needs its own backups:

- `~/container-data/infisical/backups` — nightly `pg_dump` from `backup.sh` (02:30 UTC, newest 14 kept, results in `backup.log`)

These dumps are on the same disk as the database, so copy them elsewhere to survive losing the host. They are useless without `ENCRYPTION_KEY` from `infisical.env`.

### Restore

Into an empty `infisical` database (take a fresh `make backup` first if the old one still works):

```bash
make down
docker exec sl-db sh -c 'dropdb -U "$POSTGRES_USER" --if-exists infisical && createdb -U "$POSTGRES_USER" -O infisical infisical'
docker exec -i sl-db sh -c 'pg_restore -U "$POSTGRES_USER" --no-owner --role=infisical --exit-on-error -d infisical' < ~/container-data/infisical/backups/infisical-<stamp>.dump
make up
```

## Recovery on a new host

1. Install `age`, `sops`, `make`, `docker`, `docker compose`.
2. Place age private key at `~/.config/age/keys.txt` (chmod 600).
3. Symlink: `mkdir -p ~/.config/sops/age && ln -s ~/.config/age/keys.txt ~/.config/sops/age/keys.txt`.
4. Clone repo, then bring up the gmailit stack so `sl-db` is running.
5. If `sl-db` is new, create the `infisical` role with the password from `DB_CONNECTION_URI`: `docker exec -it sl-db sh -c 'createuser -U "$POSTGRES_USER" -P infisical'`.
6. `cd infisical` and restore the latest dump (see [Restore](#restore)).
7. `make up`, then `make install-cron`.

## Rotating keys

```bash
openssl rand -hex 16   # generate; run twice if rotating both
make edit              # paste new value(s)
make restart
```

**Warning**: rotating `ENCRYPTION_KEY` after secrets exist in the DB makes them unreadable. Only rotate it on a fresh install, or with a planned re-encryption migration. `AUTH_SECRET` is safe to rotate at any time — only effect is invalidating existing sessions (users log in again).
