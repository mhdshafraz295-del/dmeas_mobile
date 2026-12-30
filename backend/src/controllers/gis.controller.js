import { sendSuccess } from '../utils/apiResponse.js';

export class GisController {
  constructor({service}) { this.service=service; }
  listZones=async(req,res)=>sendSuccess(res,{message:'GIS zones retrieved.',data:{items:await this.service.listZones(actor(req))}});
  createZone=async(req,res)=>sendSuccess(res,{statusCode:201,message:'GIS zone created.',data:{id:await this.service.saveZone({input:req.body,actor:actor(req)})}});
  updateZone=async(req,res)=>sendSuccess(res,{message:'GIS zone updated.',data:{id:await this.service.saveZone({id:Number(req.params.id),input:req.body,actor:actor(req)})}});
  listPlaces=async(req,res)=>sendSuccess(res,{message:'GIS locations retrieved.',data:{items:await this.service.listPlaces(actor(req))}});
  createPlace=async(req,res)=>sendSuccess(res,{statusCode:201,message:'GIS location created.',data:{id:await this.service.savePlace({input:req.body,actor:actor(req)})}});
  updatePlace=async(req,res)=>sendSuccess(res,{message:'GIS location updated.',data:{id:await this.service.savePlace({id:Number(req.params.id),input:req.body,actor:actor(req)})}});
  shareLocation=async(req,res)=>sendSuccess(res,{statusCode:201,message:'Location update recorded.',data:await this.service.shareLocation({input:req.body,actor:actor(req)})});
  listLocations=async(req,res)=>sendSuccess(res,{message:'Authorized location updates retrieved.',data:{items:await this.service.listLocations(actor(req),{history:req.query.history==='true',from:req.query.from,to:req.query.to})}});
  listZoneEvents=async(req,res)=>sendSuccess(res,{message:'Geofence events retrieved.',data:{items:await this.service.listZoneEvents(actor(req),{from:req.query.from,to:req.query.to})}});
}
function actor(req) { return {userId:req.auth.userId,role:req.auth.role}; }
