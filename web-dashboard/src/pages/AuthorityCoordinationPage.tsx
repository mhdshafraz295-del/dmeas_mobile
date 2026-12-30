import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react';
import { AlertTriangle, Check, RefreshCw, Send, Shield, Users } from 'lucide-react';
import { apiRequest, ApiRequestError } from '../api/client';
import { AdminLayout } from '../components/AdminLayout';
import '../styles/authorityCoordination.css';

const DISTRICTS = ['Ampara','Anuradhapura','Badulla','Batticaloa','Colombo','Galle','Gampaha','Hambantota','Jaffna','Kalutara','Kandy','Kegalle','Kilinochchi','Kurunegala','Mannar','Matale','Matara','Monaragala','Mullaitivu','Nuwara Eliya','Polonnaruwa','Puttalam','Ratnapura','Trincomalee','Vavuniya'];
const TYPES = ['dmc','police','fire_rescue','hospital_ambulance','local_government'] as const;
const CATEGORIES = ['flood','landslide','cyclone','tsunami','drought','fire','medical','accident','other'] as const;
type AuthorityType = typeof TYPES[number];
interface Incident { id:number; disasterType:string; targetService:string; severity:string; district:string; locationText:string; description:string; status:string; createdAt:string; }
interface Authority { id:number; name:string; authorityType:AuthorityType; district:string; contactName:string|null; contactEmail:string|null; contactPhone:string|null; categories:string[]; isActive:boolean; }
interface Team { id:number; authorityId:number; authorityName:string; district:string; name:string; teamType:string; personnel:string|null; vehicle:string|null; availability:string; isActive:boolean; }
interface Notification { id:number; authorityId:number; authorityName:string; kind:string; deliveryStatus:string; notifiedAt:string|null; responseReason:string|null; }
interface Assignment { id:number; teamId:number; teamName:string; responsibleOfficerName:string; status:string; assignedAt:string; dispatchedAt:string|null; arrivedAt:string|null; completedAt:string|null; }
interface Action { id:number; action:string; actorName:string|null; createdAt:string; }
interface Escalation { id:number; authorityName:string|null; reason:string; escalatedAt:string; status:string; }
interface Detail { incident:Incident; notifications:Notification[]; assignments:Assignment[]; actions:Action[]; escalations:Escalation[]; }
const emptyAuthority = { name:'', authority_type:'dmc' as AuthorityType, district:'Colombo', contact_name:'', contact_email:'', contact_phone:'', categories:['*'] as string[], is_active:true };

function messageOf(error:unknown, fallback:string) { return error instanceof ApiRequestError ? error.message : fallback; }
function date(value:string|null|undefined) { return value ? new Date(value).toLocaleString() : '—'; }

export function AuthorityCoordinationPage() {
  const [incidents,setIncidents] = useState<Incident[]>([]);
  const [authorities,setAuthorities] = useState<Authority[]>([]);
  const [teams,setTeams] = useState<Team[]>([]);
  const [detail,setDetail] = useState<Detail|null>(null);
  const [selectedId,setSelectedId] = useState<number|null>(null);
  const [loading,setLoading] = useState(true);
  const [saving,setSaving] = useState(false);
  const [error,setError] = useState<string|null>(null);
  const [notice,setNotice] = useState<string|null>(null);
  const [authorityForm,setAuthorityForm] = useState(emptyAuthority);
  const [teamForm,setTeamForm] = useState({ authority_id:0,name:'',team_type:'Rescue',personnel:'',vehicle:'',availability:'available',is_active:true });
  const [forwardAuthority,setForwardAuthority] = useState(0);
  const [teamId,setTeamId] = useState(0);
  const [responsibleId,setResponsibleId] = useState('');
  const [declineReason,setDeclineReason] = useState('');
  const [escalationReason,setEscalationReason] = useState('Supervisor review requested.');
  const [authorityEditId,setAuthorityEditId] = useState<number|null>(null);
  const [teamEditId,setTeamEditId] = useState<number|null>(null);

  const load = useCallback(async () => {
    setLoading(true); setError(null);
    try {
      const [i,a,t] = await Promise.all([
        apiRequest<{items:Incident[]}>('/api/module3/incidents'),
        apiRequest<{items:Authority[]}>('/api/module3/authorities'),
        apiRequest<{items:Team[]}>('/api/module3/teams'),
      ]);
      setIncidents(i.data.items); setAuthorities(a.data.items); setTeams(t.data.items);
    } catch (e) { setError(messageOf(e,'Unable to load authority coordination data.')); }
    finally { setLoading(false); }
  },[]);
  const loadDetail = useCallback(async (id:number) => {
    setSelectedId(id); setDetail(null);
    try { const r=await apiRequest<Detail>(`/api/module3/incidents/${id}`); setDetail(r.data); }
    catch(e) { setError(messageOf(e,'Unable to load incident details.')); }
  },[]);
  useEffect(()=>{ void load(); },[load]);
  useEffect(()=>{ if(selectedId!==null) void loadDetail(selectedId); },[selectedId,loadDetail]);
  const relevantAuthorities = useMemo(()=> detail ? authorities.filter(a=>a.isActive&&(a.district===detail.incident.district || a.district==='ALL')) : [],[authorities,detail]);
  const availableTeams = useMemo(()=> detail ? teams.filter(t=>t.isActive && t.availability==='available' && (t.district===detail.incident.district || t.district==='ALL')) : [],[teams,detail]);

  async function run(action:()=>Promise<unknown>, success:string) { setSaving(true); setError(null); setNotice(null); try { await action(); setNotice(success); await load(); if(selectedId!==null) await loadDetail(selectedId); } catch(e) { setError(messageOf(e,'The request could not be completed.')); } finally { setSaving(false); } }
  async function saveAuthority(e:FormEvent) { e.preventDefault(); const id=authorityEditId; await run(()=>apiRequest(`/api/module3/authorities${id?`/${id}`:''}`,{method:id?'PATCH':'POST',body:authorityForm}), id?'Authority updated.':'Authority saved.'); setAuthorityForm(emptyAuthority); setAuthorityEditId(null); }
  async function saveTeam(e:FormEvent) { e.preventDefault(); const id=teamEditId; await run(()=>apiRequest(`/api/module3/teams${id?`/${id}`:''}`,{method:id?'PATCH':'POST',body:teamForm}), id?'Response team updated.':'Response team saved.'); setTeamForm({authority_id:0,name:'',team_type:'Rescue',personnel:'',vehicle:'',availability:'available',is_active:true}); setTeamEditId(null); }
  async function route() { if(selectedId!==null) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/route`,{method:'POST'}),'Incident routed to matching authorities.'); }
  async function forward() { if(selectedId!==null && forwardAuthority) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/forward`,{method:'POST',body:{authority_id:forwardAuthority}}),'Incident forwarded.'); }
  async function assign() { if(selectedId!==null && teamId && responsibleId) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/assignments`,{method:'POST',body:{team_id:teamId,responsible_officer_id:Number(responsibleId)}}),'Response team assigned.'); }
  async function updateDispatch(id:number,status:string) { await run(()=>apiRequest(`/api/module3/assignments/${id}/status`,{method:'PATCH',body:{status}}),`Assignment marked ${status}.`); }
  async function respond(authorityId:number,response:'accept'|'decline') { if(selectedId!==null) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/authorities/${authorityId}/respond`,{method:'POST',body:{response,reason:response==='decline'?declineReason:null}}),`Incident ${response==='accept'?'accepted':'declined'}.`); }
  async function retryNotification(id:number) { if(selectedId!==null) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/notifications/${id}/retry`,{method:'POST'}),'Notification retry attempted; check delivery status.'); }
  async function updateEscalation(id:number,status:'acknowledged'|'closed') { await run(()=>apiRequest(`/api/module3/escalations/${id}/status`,{method:'PATCH',body:{status}}),`Escalation ${status}.`); }
  async function escalate() { if(selectedId!==null) await run(()=>apiRequest(`/api/module3/incidents/${selectedId}/escalations`,{method:'POST',body:{reason:escalationReason,authority_id:authorities.find(a=>a.authorityType==='dmc' && (a.district===detail?.incident.district || a.district==='ALL'))?.id??null}}),'Escalation recorded.'); }

  return <AdminLayout title="Authority Coordination" onRefresh={load} refreshing={loading}>
    <div className="coord-page">
      {error && <div className="coord-banner error" role="alert">{error}</div>}{notice && <div className="coord-banner success" role="status">{notice}</div>}
      <section className="coord-overview"><div><Shield/><span><b>Authority Coordination Dashboard</b><small>Route incidents, coordinate teams, and track response history.</small></span></div><button className="btn btn-secondary" onClick={()=>void load()} disabled={loading}><RefreshCw size={15}/>Refresh</button></section>
      <div className="coord-layout">
        <section className="coord-card coord-incidents"><header><h2>Incident Management</h2><span>{incidents.length} incidents</span></header>
          {loading ? <p className="coord-muted">Loading incidents…</p> : incidents.length===0 ? <p className="coord-muted">No incidents available.</p> : <div className="coord-list">{incidents.map(i=><button key={i.id} className={`coord-incident ${selectedId===i.id?'selected':''}`} onClick={()=>setSelectedId(i.id)}><span><b>#{i.id} · {i.disasterType}</b><small>{i.district} · {i.locationText}</small></span><span className={`coord-status ${i.status}`}>{i.status}</span></button>)}</div>}
        </section>
        <section className="coord-card coord-detail"><header><h2>Incident Details</h2>{detail&&<span>#{detail.incident.id}</span>}</header>
          {!detail ? <p className="coord-muted">Select an incident to inspect its coordination state.</p> : <>
            <dl className="coord-facts"><div><dt>Category</dt><dd>{detail.incident.disasterType}</dd></div><div><dt>Severity</dt><dd>{detail.incident.severity}</dd></div><div><dt>District</dt><dd>{detail.incident.district}</dd></div><div><dt>Status</dt><dd>{detail.incident.status}</dd></div><div className="wide"><dt>Location</dt><dd>{detail.incident.locationText}</dd></div><div className="wide"><dt>Description</dt><dd>{detail.incident.description}</dd></div></dl>
            <div className="coord-section"><h3>Authority Notifications</h3><div className="coord-actions"><button className="btn btn-primary" disabled={saving} onClick={()=>void route()}><Send size={14}/>Route by category and district</button><select value={forwardAuthority} onChange={e=>setForwardAuthority(Number(e.target.value))}><option value={0}>Choose authority to forward</option>{relevantAuthorities.map(a=><option key={a.id} value={a.id}>{a.name} · {a.authorityType}</option>)}</select><button className="btn btn-secondary" disabled={saving||!forwardAuthority} onClick={()=>void forward()}>Forward</button></div>{detail.notifications.length===0?<p className="coord-muted">No notification records.</p>:detail.notifications.map(n=><div className="coord-row" key={n.id}><span><b>{n.authorityName}</b><small>{n.kind} · {date(n.notifiedAt)}</small></span><span className={`coord-status ${n.deliveryStatus}`}>{n.deliveryStatus}</span>{n.deliveryStatus==='failed'&&<button className="coord-icon-btn" disabled={saving} onClick={()=>void retryNotification(n.id)}>Retry email</button>}{(n.kind==='routed'||n.kind==='forwarded')&&<><button className="coord-icon-btn" disabled={saving} title="Accept" onClick={()=>void respond(n.authorityId,'accept')}><Check size={15}/></button><input aria-label="Decline reason" placeholder="Decline reason" value={declineReason} onChange={e=>setDeclineReason(e.target.value)}/><button className="coord-icon-btn" disabled={saving||!declineReason.trim()} title="Decline" onClick={()=>void respond(n.authorityId,'decline')}>Decline</button></>}</div>)}</div>
            <div className="coord-section"><h3>Response Team Assignment</h3><div className="coord-actions"><select value={teamId} onChange={e=>setTeamId(Number(e.target.value))}><option value={0}>Available team</option>{availableTeams.map(t=><option key={t.id} value={t.id}>{t.name} · {t.authorityName}</option>)}</select><input aria-label="Responsible officer ID" placeholder="Responsible officer ID" value={responsibleId} onChange={e=>setResponsibleId(e.target.value)}/><button className="btn btn-primary" disabled={saving||!teamId||!responsibleId} onClick={()=>void assign()}>Assign team</button></div>{detail.assignments.length===0?<p className="coord-muted">No team assignments.</p>:detail.assignments.map(a=><div className="coord-row" key={a.id}><span><b>{a.teamName}</b><small>{a.responsibleOfficerName} · assigned {date(a.assignedAt)}</small><small>Dispatch {date(a.dispatchedAt)} · Arrival {date(a.arrivedAt)} · Complete {date(a.completedAt)}</small></span><span className={`coord-status ${a.status}`}>{a.status}</span>{a.status==='assigned'&&<button className="btn btn-secondary" onClick={()=>void updateDispatch(a.id,'dispatched')}>Dispatch</button>}{a.status==='dispatched'&&<button className="btn btn-secondary" onClick={()=>void updateDispatch(a.id,'arrived')}>Arrived</button>}{a.status==='arrived'&&<button className="btn btn-secondary" onClick={()=>void updateDispatch(a.id,'completed')}>Complete</button>}</div>)}</div>
            <div className="coord-section"><h3>Escalation Management</h3><div className="coord-actions"><input value={escalationReason} onChange={e=>setEscalationReason(e.target.value)} aria-label="Escalation reason"/><button className="btn btn-secondary" disabled={saving} onClick={()=>void escalate()}><AlertTriangle size={14}/>Escalate</button></div>{detail.escalations.map(e=><div className="coord-row" key={e.id}><span><b>{e.authorityName??'Supervisor / DMC'}</b><small>{e.reason} · {date(e.escalatedAt)}</small></span><span className="coord-status">{e.status}</span>{e.status==='open'&&<button className="coord-icon-btn" disabled={saving} onClick={()=>void updateEscalation(e.id,'acknowledged')}>Acknowledge</button>}{e.status==='acknowledged'&&<button className="coord-icon-btn" disabled={saving} onClick={()=>void updateEscalation(e.id,'closed')}>Close</button>}</div>)}</div>
            <div className="coord-section"><h3>Incident Action History</h3>{detail.actions.length===0&&detail.notifications.length===0&&detail.assignments.length===0&&detail.escalations.length===0?<p className="coord-muted">No actions recorded.</p>:<>{detail.actions.map(a=><div className="coord-history" key={`a${a.id}`}><span>{a.action}</span><small>{a.actorName??'System'} · {date(a.createdAt)}</small></div>)}{detail.notifications.map(n=><div className="coord-history" key={`n${n.id}`}><span>{n.kind} · {n.authorityName} · {n.deliveryStatus}</span><small>{date(n.notifiedAt)}</small></div>)}{detail.assignments.map(a=><div className="coord-history" key={`t${a.id}`}><span>Team {a.teamName} · {a.status}</span><small>{date(a.assignedAt)} · {date(a.dispatchedAt)} · {date(a.arrivedAt)} · {date(a.completedAt)}</small></div>)}{detail.escalations.map(e=><div className="coord-history" key={`e${e.id}`}><span>Escalated · {e.reason}</span><small>{date(e.escalatedAt)}</small></div>)}</>}</div>
          </>}
        </section>
      </div>
      <div className="coord-admin-grid"><section className="coord-card"><header><h2>Authority Directory</h2><small>Authority type, coverage, contacts, and categories</small></header><form className="coord-form" onSubmit={e=>void saveAuthority(e)}><input required placeholder="Authority name" value={authorityForm.name} onChange={e=>setAuthorityForm({...authorityForm,name:e.target.value})}/><select value={authorityForm.authority_type} onChange={e=>setAuthorityForm({...authorityForm,authority_type:e.target.value as AuthorityType})}>{TYPES.map(t=><option key={t} value={t}>{t.replaceAll('_',' ')}</option>)}</select><select value={authorityForm.district} onChange={e=>setAuthorityForm({...authorityForm,district:e.target.value})}><option value="ALL">All districts</option>{DISTRICTS.map(d=><option key={d}>{d}</option>)}</select><input placeholder="Contact name" value={authorityForm.contact_name} onChange={e=>setAuthorityForm({...authorityForm,contact_name:e.target.value})}/><input placeholder="Contact email" type="email" value={authorityForm.contact_email} onChange={e=>setAuthorityForm({...authorityForm,contact_email:e.target.value})}/><input placeholder="Contact phone" value={authorityForm.contact_phone} onChange={e=>setAuthorityForm({...authorityForm,contact_phone:e.target.value})}/><select multiple aria-label="Routed categories" value={authorityForm.categories} onChange={e=>setAuthorityForm({...authorityForm,categories:Array.from(e.target.selectedOptions,o=>o.value)})}><option value="*">All categories</option>{CATEGORIES.map(c=><option key={c}>{c}</option>)}</select><button className="btn btn-primary" disabled={saving}>{authorityEditId?'Update authority':'Add authority'}</button>{authorityEditId&&<button type="button" className="btn btn-secondary" onClick={()=>{setAuthorityEditId(null);setAuthorityForm(emptyAuthority);}}>Cancel edit</button>}</form>{authorities.map(a=><div className="coord-row" key={a.id}><span><b>{a.name}</b><small>{a.authorityType} · {a.district} · {a.contactEmail??'no email'}</small></span><span className={`coord-status ${a.isActive?'active':'inactive'}`}>{a.isActive?'active':'inactive'}</span><button className="coord-icon-btn" onClick={()=>{setAuthorityEditId(a.id);setAuthorityForm({name:a.name,authority_type:a.authorityType,district:a.district,contact_name:a.contactName??'',contact_email:a.contactEmail??'',contact_phone:a.contactPhone??'',categories:a.categories,is_active:a.isActive});}}>Edit</button></div>)}</section>
        <section className="coord-card"><header><h2><Users size={17}/>Response Teams</h2><small>Manage availability and assignment pool</small></header><form className="coord-form" onSubmit={e=>void saveTeam(e)}><select required value={teamForm.authority_id} onChange={e=>setTeamForm({...teamForm,authority_id:Number(e.target.value)})}><option value={0}>Select authority</option>{authorities.map(a=><option key={a.id} value={a.id}>{a.name}</option>)}</select><input required placeholder="Team name" value={teamForm.name} onChange={e=>setTeamForm({...teamForm,name:e.target.value})}/><input required placeholder="Team type" value={teamForm.team_type} onChange={e=>setTeamForm({...teamForm,team_type:e.target.value})}/><input placeholder="Personnel" value={teamForm.personnel} onChange={e=>setTeamForm({...teamForm,personnel:e.target.value})}/><input placeholder="Vehicle" value={teamForm.vehicle} onChange={e=>setTeamForm({...teamForm,vehicle:e.target.value})}/><select value={teamForm.availability} onChange={e=>setTeamForm({...teamForm,availability:e.target.value})}><option value="available">Available</option><option value="busy">Busy</option><option value="unavailable">Unavailable</option></select><button className="btn btn-primary" disabled={saving||!teamForm.authority_id}>{teamEditId?'Update response team':'Add response team'}</button>{teamEditId&&<button type="button" className="btn btn-secondary" onClick={()=>{setTeamEditId(null);setTeamForm({authority_id:0,name:'',team_type:'Rescue',personnel:'',vehicle:'',availability:'available',is_active:true});}}>Cancel edit</button>}</form>{teams.map(t=><div className="coord-row" key={t.id}><span><b>{t.name}</b><small>{t.teamType} · {t.authorityName} · {t.district} · {t.vehicle??'No vehicle'}</small></span><span className={`coord-status ${t.availability}`}>{t.availability}</span><button className="coord-icon-btn" onClick={()=>{setTeamEditId(t.id);setTeamForm({authority_id:t.authorityId,name:t.name,team_type:t.teamType,personnel:t.personnel??'',vehicle:t.vehicle??'',availability:t.availability,is_active:t.isActive});}}>Edit</button></div>)}</section></div>
    </div>
  </AdminLayout>;
}
