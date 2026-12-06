# ETNAir : environnement Docker

Environnement de developpement de la plateforme ETNAir : une base PostgreSQL, une API Node.js (Express) et pgAdmin, lances avec Docker Compose.

## Demarrage rapide

```bash
git clone <URL_DU_DEPOT> etnair && cd etnair && docker compose up -d --build
```

Remplacer `<URL_DU_DEPOT>` par l'adresse du depot Git.

## Verifier que tout fonctionne

```bash
docker compose ps                # db "healthy", api et pgadmin "running"
curl http://localhost:3000       # {"message":"Hello, ETNAir!"}
```

Le navigateur sur http://localhost:3000 affiche le meme message.

## Prerequis

- Docker et le plugin Docker Compose (`docker compose version`)
- Les ports **3000** (API), **5050** (pgAdmin) et ceux de Docker libres sur la machine

## Architecture

```
etnair/
├── api/                    Code Node.js Express + Dockerfile
├── db/
│   ├── init/               Scripts SQL d'initialisation (creation des tables)
│   └── db_data/            Donnees PostgreSQL persistees (cree automatiquement, ignore par Git)
├── docker-compose.yml
└── README.md
```

| Service | Image | Port hote | Role |
|---|---|---|---|
| `db` | postgres:16-alpine | aucun (reseau interne) | Base de donnees |
| `api` | construite depuis `api/Dockerfile` | 3000 | API Express |
| `pgadmin` | dpage/pgadmin4 | 5050 | Interface web d'administration |

Les trois services sont sur le reseau dedie `etnair_network`. Ils se joignent par le nom du service : l'API se connecte a la base avec `DB_HOST=db`. La base n'est pas exposee sur l'hote.

## Variables d'environnement

Definies dans `docker-compose.yml`.

| Variable | Valeur | Service |
|---|---|---|
| `POSTGRES_USER` / `DB_USER` | `etnair_user` | db / api |
| `POSTGRES_PASSWORD` / `DB_PASSWORD` | `etnair_pass` | db / api |
| `POSTGRES_DB` / `DB_NAME` | `etnair_db` | db / api |
| `DB_HOST` | `db` | api |
| `PGADMIN_DEFAULT_EMAIL` | `admin@etnair.com` | pgadmin |
| `PGADMIN_DEFAULT_PASSWORD` | `admin` | pgadmin |

Ces identifiants sont uniquement pour le developpement. Ne pas les utiliser en production.

## pgAdmin (bonus)

1. Ouvrir http://localhost:5050 et se connecter avec `admin@etnair.com` / `admin`.
2. Clic droit sur **Servers** > **Register** > **Server**.
3. Onglet *General* : nom `etnair`.
4. Onglet *Connection* : Host `db`, Port `5432`, Database `etnair_db`, Username `etnair_user`, Password `etnair_pass`.

## Initialisation de la base (bonus)

Les fichiers `.sql` du dossier `db/init/` sont executes automatiquement, dans l'ordre alphabetique, **au premier demarrage uniquement** (quand `db/db_data` est vide). Le fichier `01-schema.sql` cree les tables de la plateforme.

Pour rejouer l'initialisation :

```bash
docker compose down
sudo rm -rf db/db_data
docker compose up -d
```

## Commandes utiles

| Action | Commande |
|---|---|
| Voir les logs de l'API | `docker compose logs -f api` |
| Arreter l'environnement | `docker compose down` |
| Reconstruire l'API apres modification | `docker compose up -d --build api` |
| Ouvrir psql | `docker compose exec db psql -U etnair_user -d etnair_db` |
| Lister les tables | `docker compose exec db psql -U etnair_user -d etnair_db -c '\dt'` |

## Depannage

- **Port deja utilise** : arreter ce qui occupe le port 3000 ou 5050, ou changer le mapping `ports:` dans `docker-compose.yml`.
- **L'API ne demarre pas** : verifier que `db` est `healthy` avec `docker compose ps`, puis lire `docker compose logs db`.
- **Les tables n'existent pas** : les scripts de `db/init/` ne tournent que si `db/db_data` est vide (voir ci-dessus).
