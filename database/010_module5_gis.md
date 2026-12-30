# Module 5 GIS migration

Apply `010_module5_gis.sql` after `009_module3_authority_dispatch.sql` using the project's normal MariaDB/MySQL migration process. The migration only creates new GIS tables and foreign keys; it does not update or delete existing rows. It expects the existing `users`, `incidents`, and Module 3 `response_teams` tables.

The migration was not run as part of the Module 5 source changes. Until it is applied, `/api/gis` endpoints that query the new tables will return a database error.

## GIS API

- `GET /api/gis/zones`, `POST /api/gis/zones`, `PATCH /api/gis/zones/:id`
- `GET /api/gis/places`, `POST /api/gis/places`, `PATCH /api/gis/places/:id`
- Civilian `GET /api/gis/zones` returns active emergency zones only; civilian `GET /api/gis/places` returns active shelters, hospitals, and safe points only.
- `POST /api/gis/locations` (officer location sharing; optional assigned `team_id`)
- `GET /api/gis/locations?history=true&from=<ISO-8601>&to=<ISO-8601>`
- `GET /api/gis/zone-events?from=<ISO-8601>&to=<ISO-8601>`

Administrators manage zones and places. Officers can read their approved district's GIS data and submit their own GPS updates. Response-team sharing is accepted only for an active assignment where the officer is the responsible officer. Live points expire from the current location layer after two minutes; historical rows are retained.
