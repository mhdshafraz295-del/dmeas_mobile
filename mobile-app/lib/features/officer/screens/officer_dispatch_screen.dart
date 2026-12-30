import 'package:flutter/material.dart';
import 'package:dmeas_mobile/core/theme/app_spacing.dart';
import 'package:dmeas_mobile/core/widgets/dmeas_status_banner.dart';
import 'package:dmeas_mobile/features/incidents/models/incident.dart';
import 'package:dmeas_mobile/features/officer/services/http_authority_dispatch_service.dart';

class OfficerDispatchScreen extends StatefulWidget {
  const OfficerDispatchScreen({super.key, required this.report, required this.service});
  final IncidentReport report;
  final HttpAuthorityDispatchService service;

  @override
  State<OfficerDispatchScreen> createState() => _OfficerDispatchScreenState();
}

class _OfficerDispatchScreenState extends State<OfficerDispatchScreen> {
  Map<String, Object?>? _detail;
  List<Map<String, Object?>> _authorities = <Map<String, Object?>>[];
  List<Map<String, Object?>> _teams = <Map<String, Object?>>[];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _notice;
  int? _authorityId;
  int? _teamId;
  final _officerId = TextEditingController();
  final _reason = TextEditingController(text: 'No authority accepted within the configured response window.');

  List<Map<String, Object?>> _list(Object? value) => value is List ? value.whereType<Map<String, Object?>>().toList() : <Map<String, Object?>>[];
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _officerId.dispose(); _reason.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final results = await Future.wait([
      widget.service.get('/incidents/${widget.report.id}'),
      widget.service.get('/authorities'),
      widget.service.get('/teams?available=true'),
    ]);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (results.any((result) => !result.isSuccess)) {
        _error = results.firstWhere((result) => !result.isSuccess).message;
        return;
      }
      _detail = results[0].data;
      _authorities = _list(results[1].data?['items']);
      _teams = _list(results[2].data?['items']);
    });
  }

  Future<void> _run(Future<dynamic> Function() action, String message) async {
    setState(() { _saving = true; _error = null; _notice = null; });
    final result = await action();
    if (!mounted) return;
    if (result.isSuccess) { setState(() => _notice = message); await _load(); }
    else { setState(() => _error = result.message); }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _respond(int authorityId, String response) async {
    final reason = response == 'decline' ? await _askReason() : null;
    if (response == 'decline' && (reason == null || reason.trim().isEmpty)) return;
    await _run(() => widget.service.post('/incidents/${widget.report.id}/authorities/$authorityId/respond', <String,Object?>{'response':response,'reason':reason}), response == 'accept' ? 'Incident accepted.' : 'Incident declined.');
  }
  Future<void> _retryNotification(int notificationId) => _run(
    () => widget.service.post('/incidents/${widget.report.id}/notifications/$notificationId/retry'),
    'Notification retry attempted; check delivery status.',
  );
  Future<void> _updateEscalation(int id, String status) => _run(
    () => widget.service.patch('/escalations/$id/status', <String,Object?>{'status':status}),
    'Escalation $status.',
  );
  Future<String?> _askReason() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Decline incident'), content: TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Reason')),
      actions: [TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(context,controller.text.trim()),child:const Text('Decline'))],
    ));
    controller.dispose(); return value;
  }

  @override
  Widget build(BuildContext context) {
    final incident = _detail?['incident'] is Map<String,Object?> ? _detail!['incident'] as Map<String,Object?> : <String,Object?>{};
    final notifications = _list(_detail?['notifications']);
    final assignments = _list(_detail?['assignments']);
    final actions = _list(_detail?['actions']);
    final escalations = _list(_detail?['escalations']);
    return Scaffold(
      appBar: AppBar(title: Text('Incident #${widget.report.id} coordination'), actions:[IconButton(onPressed:_loading?null:_load,icon:const Icon(Icons.refresh_rounded),tooltip:'Refresh')]),
      body: _loading ? const Center(child:CircularProgressIndicator()) : RefreshIndicator(
        onRefresh:_load,
        child: ListView(padding:const EdgeInsets.all(AppSpacing.md),children:[
          if(_error!=null) DmeasStatusBanner(message:_error!,tone:StatusBannerTone.error),
          if(_notice!=null) DmeasStatusBanner(message:_notice!,tone:StatusBannerTone.success),
          Card(child:Padding(padding:const EdgeInsets.all(AppSpacing.md),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${incident['disasterType']??widget.report.disasterType} · ${incident['district']??widget.report.district}',style:Theme.of(context).textTheme.titleMedium),
            const SizedBox(height:8),Text('ID: #${incident['id']??widget.report.id}  |  Severity: ${incident['severity']??widget.report.severity}  |  Status: ${incident['status']??widget.report.status}'),
            const SizedBox(height:4),Text('Location: ${incident['locationText']??widget.report.locationText}'),
            const SizedBox(height:8),Text((incident['description']??widget.report.description).toString()),
          ]))),
          _section('Authority notifications',[
            FilledButton.tonalIcon(onPressed:_saving?null:()=>_run(()=>widget.service.post('/incidents/${widget.report.id}/route'),'Incident routed.'),icon:const Icon(Icons.alt_route),label:const Text('Route by category and district')),
            if(notifications.isEmpty) const Text('No authority notifications recorded.'),
            ...notifications.map((n)=>Card(child:ListTile(title:Text('${n['authorityName']} · ${n['deliveryStatus']}'),subtitle:Text('${n['kind']} · ${n['notifiedAt']??'Not sent'}'),trailing:(['routed','forwarded'].contains(n['kind'])||n['deliveryStatus']=='failed')?Wrap(children:[if(['routed','forwarded'].contains(n['kind']))IconButton(onPressed:_saving?null:()=>_respond((n['authorityId'] as num).toInt(),'accept'),icon:const Icon(Icons.check_circle_outline),tooltip:'Accept'),IconButton(onPressed:_saving?null:()=>_respond((n['authorityId'] as num).toInt(),'decline'),icon:const Icon(Icons.cancel_outlined),tooltip:'Decline with reason'),if(n['deliveryStatus']=='failed')IconButton(onPressed:_saving?null:()=>_retryNotification((n['id'] as num).toInt()),icon:const Icon(Icons.refresh),tooltip:'Retry notification')]):null))),
            DropdownButtonFormField<int>(initialValue:_authorityId,decoration:const InputDecoration(labelText:'Forward to authority'),items:_authorities.map((a)=>DropdownMenuItem(value:(a['id'] as num).toInt(),child:Text('${a['name']} · ${a['authorityType']}'))).toList(),onChanged:(value)=>setState(()=>_authorityId=value)),
            const SizedBox(height:8),OutlinedButton.icon(onPressed:_saving||_authorityId==null?null:()=>_run(()=>widget.service.post('/incidents/${widget.report.id}/forward',<String,Object?>{'authority_id':_authorityId}), 'Incident forwarded.'),icon:const Icon(Icons.forward),label:const Text('Forward incident')),
          ]),
          _section('Response team assignment and dispatch',[
            if(_teams.isEmpty) const Text('No available teams are configured for this district.'),
            DropdownButtonFormField<int>(initialValue:_teamId,decoration:const InputDecoration(labelText:'Available response team'),items:_teams.where((t)=>t['district']==widget.report.district||t['district']=='ALL').map((t)=>DropdownMenuItem(value:(t['id'] as num).toInt(),child:Text('${t['name']} · ${t['authorityName']}'))).toList(),onChanged:(value)=>setState(()=>_teamId=value)),
            const SizedBox(height:8),TextField(controller:_officerId,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Responsible officer user ID (optional; defaults to you)')),
            const SizedBox(height:8),FilledButton.tonal(onPressed:_saving||_teamId==null?null:()=>_run(()=>widget.service.post('/incidents/${widget.report.id}/assignments',<String,Object?>{'team_id':_teamId,if(int.tryParse(_officerId.text)!=null)'responsible_officer_id':int.parse(_officerId.text)}),'Response team assigned.'),child:const Text('Assign team')),
            if(assignments.isEmpty) const Padding(padding:EdgeInsets.only(top:8),child:Text('No team assignments.')),
            ...assignments.map((a)=>Card(child:Padding(padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${a['teamName']} · ${a['status']}',style:const TextStyle(fontWeight:FontWeight.w700)),Text('Responsible: ${a['responsibleOfficerName']}'),Text('Assigned ${a['assignedAt']} · Dispatched ${a['dispatchedAt']??'—'} · Arrived ${a['arrivedAt']??'—'} · Completed ${a['completedAt']??'—'}'),
              Wrap(spacing:6,children:[if(a['status']=='assigned')TextButton(onPressed:_saving?null:()=>_updateAssignment((a['id'] as num).toInt(),'dispatched'),child:const Text('Dispatch')),if(a['status']=='dispatched')TextButton(onPressed:_saving?null:()=>_updateAssignment((a['id'] as num).toInt(),'arrived'),child:const Text('Mark arrived')),if(a['status']=='arrived')TextButton(onPressed:_saving?null:()=>_updateAssignment((a['id'] as num).toInt(),'completed'),child:const Text('Complete'))]),
            ])))),
          ]),
          _section('Escalation management',[
            TextField(controller:_reason,decoration:const InputDecoration(labelText:'Escalation reason')),
            const SizedBox(height:8),OutlinedButton.icon(onPressed:_saving?null:()=>_run(()=>widget.service.post('/incidents/${widget.report.id}/escalations',<String,Object?>{'reason':_reason.text.trim(),'authority_id':null}),'Escalation recorded.'),icon:const Icon(Icons.warning_amber_rounded),label:const Text('Escalate to supervisor')),
            ...escalations.map((e)=>ListTile(dense:true,title:Text('${e['status']} - ${e['reason']}'),subtitle:Text('At ${e['escalatedAt']} - ${e['authorityName']??'Supervisor / DMC'}'),trailing:e['status']=='open'?TextButton(onPressed:_saving?null:()=>_updateEscalation((e['id'] as num).toInt(),'acknowledged'),child:const Text('Acknowledge')):e['status']=='acknowledged'?TextButton(onPressed:_saving?null:()=>_updateEscalation((e['id'] as num).toInt(),'closed'),child:const Text('Close')):null)),
          ]),
          _section('Incident action history',[
            if(actions.isEmpty&&notifications.isEmpty&&assignments.isEmpty&&escalations.isEmpty) const Text('No actions recorded.'),
            ...actions.map((a)=>ListTile(dense:true,title:Text('${a['action']}'),subtitle:Text('${a['actorName']??'System'} · ${a['createdAt']}'))),
          ]),
        ]),
      ),
    );
  }

  Future<void> _updateAssignment(int id,String status) => _run(()=>widget.service.patch('/assignments/$id/status',<String,Object?>{'status':status}), 'Dispatch status updated.');
  Widget _section(String title,List<Widget> children)=>Card(margin:const EdgeInsets.only(top:AppSpacing.sm),child:Padding(padding:const EdgeInsets.all(AppSpacing.md),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(title,style:Theme.of(context).textTheme.titleSmall),const SizedBox(height:AppSpacing.sm),...children])));
}
