// Resolving a public code (a printed or scanned QR code) on Supabase.
// Part of [SupabaseApi], in a file of its own.

import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';

/// `resolve_public_code_ref`, then for an Office code `resolve_public_code`.
Future<PublicTarget?> resolvePublicCodeOn(SupabaseClient client, String code) async {
  // By ref (server#174): an imported route or stop comes back by its ref
  // and feed key, as the app knows it from the area files.
  final row = _firstRow(await client.rpc('resolve_public_code_ref', params: {'p_code': code}));
  if (row == null) return null;
  final kind = row['kind'], ref = row['ref'], feedKey = row['feed_key'];
  if (kind is! String) return null;
  if (ref is String && feedKey is String) {
    // A stop of an imported feed has no routes here since server#175
    // (null): the app takes them from the area files (rider-app#129).
    final routeRefs = row['route_refs'] as List?;
    return PublicTarget(
      kind: kind,
      id: ref,
      operatorId: feedKey,
      routeIds: routeRefs == null && kind == 'stop'
          ? null
          : [
              for (final r in routeRefs ?? const [])
                if (r is String) r,
            ],
    );
  }
  // An Office code: the plain answer has its routes.
  final office = _firstRow(await client.rpc('resolve_public_code', params: {'p_code': code}));
  if (office == null) return null;
  final id = office['id'], operatorId = office['operator_id'];
  if (id is! String || operatorId is! String) return null;
  return PublicTarget(
    kind: kind,
    id: id,
    operatorId: operatorId,
    routeIds: [
      for (final r in (office['route_ids'] as List? ?? const []))
        if (r is String) r,
    ],
  );
}

Map<dynamic, dynamic>? _firstRow(Object? rows) =>
    rows is List && rows.isNotEmpty && rows.first is Map ? rows.first as Map : null;
