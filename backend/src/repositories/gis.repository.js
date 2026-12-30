export class GisRepository {
  constructor(pool) { this.pool = pool; }

  async officerDistrict(userId, executor = this.pool) {
    const [rows] = await executor.execute(
      `SELECT district FROM officer_applications
       WHERE approved_user_id = ? AND application_status = 'approved' LIMIT 1`,
      [userId]
    );
    return rows[0]?.district ?? null;
  }

  async listZones({ district = null, activeOnly = true, publicOnly = false } = {}) {
    const where = [];
    const params = [];
    if (activeOnly) where.push('is_active = 1');
    if (publicOnly) where.push("zone_type = 'emergency'");
    if (district) { where.push('(district = ? OR district = \'ALL\')'); params.push(district); }
    const [rows] = await this.pool.execute(
      `SELECT id, name, zone_type AS zoneType, shape_type AS shapeType,
              district, center_latitude AS centerLatitude, center_longitude AS centerLongitude,
              radius_meters AS radiusMeters, polygon_coordinates AS polygonCoordinates,
              description, is_active AS isActive, created_at AS createdAt, updated_at AS updatedAt
       FROM gis_zones ${where.length ? `WHERE ${where.join(' AND ')}` : ''} ORDER BY name`, params
    );
    return rows.map((row) => ({ ...row, id: Number(row.id), isActive: Boolean(row.isActive),
      centerLatitude: row.centerLatitude == null ? null : Number(row.centerLatitude),
      centerLongitude: row.centerLongitude == null ? null : Number(row.centerLongitude),
      radiusMeters: row.radiusMeters == null ? null : Number(row.radiusMeters),
      polygonCoordinates: typeof row.polygonCoordinates === 'string' ? JSON.parse(row.polygonCoordinates) : row.polygonCoordinates }));
  }

  async saveZone(input, actorId, id = null) {
    const values = [input.name, input.zone_type, input.shape_type, input.district,
      input.center_latitude ?? null, input.center_longitude ?? null,
      input.radius_meters ?? null, input.polygon_coordinates ? JSON.stringify(input.polygon_coordinates) : null,
      input.description ?? null, input.is_active === false ? 0 : 1];
    if (id) {
      await this.pool.execute(
        `UPDATE gis_zones SET name=?, zone_type=?, shape_type=?, district=?, center_latitude=?,
         center_longitude=?, radius_meters=?, polygon_coordinates=?, description=?, is_active=? WHERE id=?`,
        [...values, id]
      );
      return Number(id);
    }
    const [result] = await this.pool.execute(
      `INSERT INTO gis_zones (name,zone_type,shape_type,district,center_latitude,center_longitude,
       radius_meters,polygon_coordinates,description,is_active,created_by) VALUES (?,?,?,?,?,?,?,?,?,?,?)`,
      [...values, actorId]
    );
    return Number(result.insertId);
  }

  async listPlaces({ district = null, activeOnly = true, publicOnly = false } = {}) {
    const where = [];
    const params = [];
    if (activeOnly) where.push('is_active = 1');
    if (publicOnly) where.push("place_type IN ('shelter','hospital','safe_point')");
    if (district) { where.push('(district = ? OR district = \'ALL\')'); params.push(district); }
    const [rows] = await this.pool.execute(
      `SELECT id,name,place_type AS placeType,district,latitude,longitude,address,
       contact_name AS contactName,contact_phone AS contactPhone,contact_email AS contactEmail,
       notes,is_active AS isActive,created_at AS createdAt FROM gis_places
       ${where.length ? `WHERE ${where.join(' AND ')}` : ''} ORDER BY place_type,name`, params
    );
    return rows.map((r) => ({ ...r, id: Number(r.id), latitude: Number(r.latitude), longitude: Number(r.longitude), isActive: Boolean(r.isActive) }));
  }

  async savePlace(input, actorId, id = null) {
    const values = [input.name,input.place_type,input.district,input.latitude,input.longitude,input.address ?? null,
      input.contact_name ?? null,input.contact_phone ?? null,input.contact_email ?? null,input.notes ?? null,input.is_active === false ? 0 : 1];
    if (id) {
      await this.pool.execute(`UPDATE gis_places SET name=?,place_type=?,district=?,latitude=?,longitude=?,address=?,contact_name=?,contact_phone=?,contact_email=?,notes=?,is_active=? WHERE id=?`, [...values,id]);
      return Number(id);
    }
    const [result] = await this.pool.execute(`INSERT INTO gis_places (name,place_type,district,latitude,longitude,address,contact_name,contact_phone,contact_email,notes,is_active,created_by) VALUES (?,?,?,?,?,?,?,?,?,?,?,?)`, [...values,actorId]);
    return Number(result.insertId);
  }

  async addLocation({ userId, teamId, latitude, longitude, sharingActive = true }) {
    const [result] = await this.pool.execute(
      `INSERT INTO gis_location_updates (user_id,response_team_id,latitude,longitude,sharing_active)
       VALUES (?,?,?,?,?)`, [userId,teamId,latitude,longitude,sharingActive ? 1 : 0]
    );
    await this.pool.execute(`UPDATE users SET last_latitude=?,last_longitude=?,last_location_at=UTC_TIMESTAMP() WHERE id=?`, [latitude,longitude,userId]);
    return Number(result.insertId);
  }

  async canShareForTeam(userId, teamId) {
    const [rows] = await this.pool.execute(
      `SELECT 1 FROM incident_team_assignments WHERE team_id=? AND responsible_officer_id=?
       AND assignment_status IN ('assigned','dispatched','arrived') LIMIT 1`, [teamId,userId]
    );
    return rows.length > 0;
  }

  async canStopTeamSharing(userId, teamId) {
    const [rows] = await this.pool.execute(
      `SELECT sharing_active FROM gis_location_updates WHERE user_id=? AND response_team_id=?
       ORDER BY recorded_at DESC,id DESC LIMIT 1`, [userId,teamId]
    );
    return Number(rows[0]?.sharing_active ?? 0) === 1;
  }

  async listLatestLocations({ district = null, history = false, from = null, to = null } = {}) {
    const params = [];
    const filters = [];
    if (!history) filters.push('gl.recorded_at >= UTC_TIMESTAMP() - INTERVAL 2 MINUTE');
    if (district) { filters.push('oa.district = ?'); params.push(district); }
    if (from) { filters.push('gl.recorded_at >= ?'); params.push(from); }
    if (to) { filters.push('gl.recorded_at <= ?'); params.push(to); }
    const limitSql = history ? 'LIMIT 1000' : '';
    const [rows] = await this.pool.execute(
      `SELECT gl.id,gl.user_id AS userId,u.full_name AS userName,gl.response_team_id AS responseTeamId,
       rt.name AS teamName,oa.district,gl.latitude,gl.longitude,gl.sharing_active AS sharingActive,gl.recorded_at AS recordedAt
       FROM gis_location_updates gl JOIN users u ON u.id=gl.user_id
       LEFT JOIN officer_applications oa ON oa.approved_user_id=gl.user_id AND oa.application_status='approved'
       LEFT JOIN response_teams rt ON rt.id=gl.response_team_id
       WHERE ${filters.join(' AND ')} ${history ? 'ORDER BY gl.recorded_at DESC' : 'ORDER BY gl.recorded_at DESC'} ${limitSql}`,
      params
    );
    const seen = new Set();
    return rows.filter((r) => {
      if (history) return true;
      const key = r.responseTeamId ? `team:${r.responseTeamId}` : `user:${r.userId}`;
      if (seen.has(key)) return false;
      seen.add(key); return true;
    }).filter((r) => history || Boolean(r.sharingActive)).map((r) => ({ ...r, id:Number(r.id),userId:Number(r.userId),responseTeamId:r.responseTeamId == null ? null : Number(r.responseTeamId),latitude:Number(r.latitude),longitude:Number(r.longitude) }));
  }

  async getZoneEvents({ district = null, from = null, to = null } = {}) {
    const params = []; const filters = [];
    if (district) { filters.push('z.district = ?'); params.push(district); }
    if (from) { filters.push('e.occurred_at >= ?'); params.push(from); }
    if (to) { filters.push('e.occurred_at <= ?'); params.push(to); }
    const [rows] = await this.pool.execute(
      `SELECT e.id,e.zone_id AS zoneId,z.name AS zoneName,e.user_id AS userId,u.full_name AS userName,
       e.response_team_id AS responseTeamId,e.event_type AS eventType,e.latitude,e.longitude,e.occurred_at AS occurredAt
       FROM gis_zone_events e JOIN gis_zones z ON z.id=e.zone_id JOIN users u ON u.id=e.user_id
       ${filters.length ? `WHERE ${filters.join(' AND ')}` : ''} ORDER BY e.occurred_at DESC LIMIT 500`, params
    );
    return rows.map((r) => ({ ...r, id:Number(r.id),zoneId:Number(r.zoneId),userId:Number(r.userId),responseTeamId:r.responseTeamId == null ? null : Number(r.responseTeamId),latitude:Number(r.latitude),longitude:Number(r.longitude) }));
  }

  async recordZoneEvent({ zoneId,userId,teamId,eventType,latitude,longitude }) {
    await this.pool.execute(`INSERT INTO gis_zone_events (zone_id,user_id,response_team_id,event_type,latitude,longitude) VALUES (?,?,?,?,?,?)`, [zoneId,userId,teamId,eventType,latitude,longitude]);
  }

  async latestZoneState(zoneId,userId,teamId) {
    const [rows] = await this.pool.execute(
      `SELECT event_type FROM gis_zone_events WHERE zone_id=? AND user_id=? AND response_team_id <=> ? ORDER BY occurred_at DESC,id DESC LIMIT 1`, [zoneId,userId,teamId]
    );
    return rows[0]?.event_type === 'entered';
  }
}
