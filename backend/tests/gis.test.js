import test from 'node:test';
import assert from 'node:assert/strict';
import { GisService } from '../src/services/gis.service.js';

function setup(overrides={}) {
  const events=[];
  const repository={
    officerDistrict:async()=> 'Colombo',
    listZones:async()=>[],
    listPlaces:async()=>[],
    canShareForTeam:async()=>true,
    canStopTeamSharing:async()=>true,
    addLocation:async()=>17,
    latestZoneState:async()=>false,
    recordZoneEvent:async(value)=>events.push(value),
    saveZone:async()=>9,
    savePlace:async()=>11,
    listLatestLocations:async()=>[],
    getZoneEvents:async()=>[],
    ...overrides,
  };
  return {service:new GisService({repository}),events};
}

test('officer location updates use actual supplied coordinates and record one circular-zone entry',async()=>{
  const zone={id:4,name:'Flood perimeter',zoneType:'emergency',shapeType:'circle',centerLatitude:6.9271,centerLongitude:79.8612,radiusMeters:1000};
  const {service,events}=setup({listZones:async()=>[zone]});
  const result=await service.shareLocation({input:{latitude:6.9271,longitude:79.8612,sharing_active:true},actor:{userId:22,role:'officer'}});
  assert.equal(result.id,17);
  assert.deepEqual(result.zones,[{id:4,name:'Flood perimeter',zoneType:'emergency'}]);
  assert.equal(events.length,1);
  assert.equal(events[0].eventType,'entered');
});

test('location sharing is rejected for an officer not responsible for the requested active team',async()=>{
  const {service}=setup({canShareForTeam:async()=>false});
  await assert.rejects(()=>service.shareLocation({input:{latitude:6.9,longitude:79.8,team_id:31},actor:{userId:22,role:'officer'}}),error=>error.code==='TEAM_LOCATION_FORBIDDEN');
});

test('civilians cannot access private GIS tracking layers',async()=>{
  const {service}=setup();
  await assert.rejects(()=>service.listLocations({userId:5,role:'civilian'}),error=>error.statusCode===403);
});

test('civilians can read public emergency zones and safe places only',async()=>{
  let zoneOptions; let placeOptions;
  const {service}=setup({
    listZones:async(options)=>{zoneOptions=options;return [{id:1,zoneType:'emergency'}];},
    listPlaces:async(options)=>{placeOptions=options;return [{id:2,placeType:'shelter'}];},
  });
  assert.equal((await service.listZones({userId:5,role:'civilian'})).length,1);
  assert.equal((await service.listPlaces({userId:5,role:'civilian'})).length,1);
  assert.equal(zoneOptions.publicOnly,true);
  assert.equal(placeOptions.publicOnly,true);
});

test('only administrators can create GIS zones and safe locations',async()=>{
  const {service}=setup();
  await assert.rejects(()=>service.saveZone({input:{},actor:{userId:22,role:'officer'}}),error=>error.code==='FORBIDDEN');
  await assert.rejects(()=>service.savePlace({input:{},actor:{userId:22,role:'officer'}}),error=>error.code==='FORBIDDEN');
});

test('polygon geofence transition uses supplied polygon and records entry',async()=>{
  const polygon={id:8,name:'Harbor area',zoneType:'restricted',shapeType:'polygon',polygonCoordinates:[[6.9,79.8],[7.0,79.8],[7.0,79.9],[6.9,79.9]]};
  const {service,events}=setup({listZones:async()=>[polygon]});
  await service.shareLocation({input:{latitude:6.95,longitude:79.85,sharing_active:true},actor:{userId:22,role:'officer'}});
  assert.equal(events[0].zoneId,8);
  assert.equal(events[0].eventType,'entered');
});
