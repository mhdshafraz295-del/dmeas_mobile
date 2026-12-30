import { AppError } from '../utils/appError.js';

const radians = (v) => v * Math.PI / 180;
function distanceMeters(lat1,lng1,lat2,lng2) {
  const dLat=radians(lat2-lat1), dLng=radians(lng2-lng1);
  const a=Math.sin(dLat/2)**2+Math.cos(radians(lat1))*Math.cos(radians(lat2))*Math.sin(dLng/2)**2;
  return 6371000*2*Math.atan2(Math.sqrt(a),Math.sqrt(1-a));
}
function contains(zone,lat,lng) {
  if(zone.shapeType==='circle') return distanceMeters(lat,lng,zone.centerLatitude,zone.centerLongitude)<=zone.radiusMeters;
  const points=zone.polygonCoordinates ?? []; let inside=false;
  for(let i=0,j=points.length-1;i<points.length;j=i++) {
    const [yi,xi]=points[i], [yj,xj]=points[j];
    const crosses=((yi>lat)!==(yj>lat)) && (lng < (xj-xi)*(lat-yi)/(yj-yi)+xi);
    if(crosses) inside=!inside;
  }
  return inside;
}

export class GisService {
  constructor({ repository }) { this.repository=repository; }
  async #scope(actor) {
    if(actor.role==='admin') return null;
    if(actor.role!=='officer') throw new AppError('You do not have permission to access GIS coordination data.',{statusCode:403,code:'FORBIDDEN'});
    const district=await this.repository.officerDistrict(actor.userId);
    if(!district) throw new AppError('An approved officer district is required.',{statusCode:403,code:'OFFICER_DISTRICT_REQUIRED'});
    return district;
  }
  async listZones(actor) {
    if(actor.role==='civilian') return this.repository.listZones({publicOnly:true});
    return this.repository.listZones({district:await this.#scope(actor)});
  }
  async saveZone({id,input,actor}) {
    if(actor.role!=='admin') throw new AppError('Only administrators can manage GIS zones.',{statusCode:403,code:'FORBIDDEN'});
    return this.repository.saveZone(input,actor.userId,id);
  }
  async listPlaces(actor) {
    if(actor.role==='civilian') return this.repository.listPlaces({publicOnly:true});
    return this.repository.listPlaces({district:await this.#scope(actor)});
  }
  async savePlace({id,input,actor}) {
    if(actor.role!=='admin') throw new AppError('Only administrators can manage GIS safe locations.',{statusCode:403,code:'FORBIDDEN'});
    return this.repository.savePlace(input,actor.userId,id);
  }
  async shareLocation({input,actor}) {
    if(actor.role!=='officer') throw new AppError('Only authenticated officers can share response location.',{statusCode:403,code:'FORBIDDEN'});
    const district=await this.#scope(actor);
    let teamId=input.team_id ?? null;
    const sharingActive=input.sharing_active!==false;
    if(teamId && sharingActive && !(await this.repository.canShareForTeam(actor.userId,teamId))) throw new AppError('You can share a team location only for a current assignment where you are the responsible officer.',{statusCode:403,code:'TEAM_LOCATION_FORBIDDEN'});
    if(teamId && !sharingActive && !(await this.repository.canStopTeamSharing(actor.userId,teamId))) throw new AppError('You can stop only a response team location share started by your account.',{statusCode:403,code:'TEAM_LOCATION_FORBIDDEN'});
    const updateId=await this.repository.addLocation({userId:actor.userId,teamId,latitude:input.latitude,longitude:input.longitude,sharingActive});
    const zones=await this.repository.listZones({district});
    for(const zone of zones) {
      if(!sharingActive) continue;
      const inside=contains(zone,input.latitude,input.longitude);
      const wasInside=await this.repository.latestZoneState(zone.id,actor.userId,teamId);
      if(inside!==wasInside) await this.repository.recordZoneEvent({zoneId:zone.id,userId:actor.userId,teamId,eventType:inside?'entered':'exited',latitude:input.latitude,longitude:input.longitude});
    }
    return {id:updateId,recordedAt:new Date().toISOString(),zones:zones.filter(z=>contains(z,input.latitude,input.longitude)).map(z=>({id:z.id,name:z.name,zoneType:z.zoneType}))};
  }
  async listLocations(actor,{history=false,from=null,to=null}={}) {
    const district=await this.#scope(actor);
    return this.repository.listLatestLocations({district,history,from,to});
  }
  async listZoneEvents(actor,{from=null,to=null}={}) {
    return this.repository.getZoneEvents({district:await this.#scope(actor),from,to});
  }
}
