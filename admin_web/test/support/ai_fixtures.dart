import 'dart:async';

import 'package:dio/dio.dart';

import 'fixtures.dart';

const pId = '11111111-1111-4111-8111-111111111111';
const cId = '22222222-2222-4222-8222-222222222222';
const iId = '33333333-3333-4333-8333-333333333333';
const jId = '44444444-4444-4444-8444-444444444444';
const sId = '55555555-5555-4555-8555-555555555555';
const hash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const providerLimits = {
  'connect_seconds': 1.0,
  'read_seconds': 1.0,
  'write_seconds': 1.0,
  'pool_seconds': 1.0,
  'dns_seconds': 1.0,
  'max_request_bytes': 4096,
  'max_response_bytes': 8192,
  'max_header_bytes': 1024,
  'max_json_depth': 16,
  'max_json_items': 1000,
  'max_concurrency': 1,
  'max_dns_addresses': 4,
  'max_embedding_batch': 8,
};
Map<String, dynamic> get providerJson => {
  'id': pId,
  'provider_key': pId,
  'version': 1,
  'state': 'DRAFT',
  'purpose': 'GENERATION',
  'created_at': '2026-12-15T00:00:00Z',
  'config_fingerprint': hash,
  'base_url': 'https://synthetic-provider.example/v1',
  'model': 'SYNTHETIC-generation',
  'adapter': 'OPENAI_RESPONSES_V1',
  'profile': 'STANDARD_V1',
  'credential_id': sId,
  'credential_configured': true,
  'credential_display': '********',
  'credential_state': 'STAGED',
  'capabilities': 'UNKNOWN',
  'activation_blockers': ['A6_LIVE_ACCEPTANCE_REQUIRED'],
};
Map<String, dynamic> get configJson => {
  'id': cId,
  'version': 2,
  'status': 'DRAFT',
  'fingerprint': hash,
  'ai_contract': 'ai-v2',
  'provider_refs': {
    'generation': {'id': pId, 'version': 1, 'sha256': hash, 'state': 'DRAFT'},
  },
  'blockers': ['A6_LIVE_ACCEPTANCE_REQUIRED'],
};
Map<String, dynamic> get indexJson => {
  'id': iId,
  'version': 1,
  'state': 'AVAILABLE',
  'environment': 'test_ui',
  'embedding_space_id': 'SYNTHETIC-space',
  'space_sha256': hash,
  'sha256': hash,
  'corpus_sha256': hash,
  'expected_count': 12,
  'stored_count': 12,
  'dimensions': 3,
  'usable': true,
  'evidence_class': 'SYNTHETIC_CONTRACT',
};
Map<String, dynamic> envelope([Map<String, dynamic> body = const {}]) => {
  'read_at': '2026-12-15T00:00:00Z',
  'snapshot_ref': {'policy_epoch': 1, 'operation_epoch': 2, 'catalog_epoch': 3},
  ...body,
};

class AiFixtureApi extends FixtureApi {
  AiFixtureApi() {
    roles = ['admin'];
  }
  String? aiCode;
  int? aiStatus;
  Completer<void>? pending;
  bool noCurrent = true, empty = false;
  bool providerPolicyReady = false;
  Future<ResponseBody> aiRespond(RequestOptions r) async {
    final path = r.uri.path.replaceFirst('/v1/', '');
    if (!path.startsWith('admin/ai/')) return super.respond(r);
    if (pending != null) await pending!.future;
    if (aiStatus != null) {
      return jsonResponse({
        'detail': {
          'code': aiCode ?? 'configuration_database_unavailable',
          'raw': 'SYNTHETIC_SECRET_REFLECTION',
        },
      }, status: aiStatus!);
    }
    if (r.method == 'POST') {
      if (path.endsWith('models/discover')) {
        return jsonResponse({
          'models': ['SYNTHETIC-generation', 'cx/gpt-5.6-luna(max)'],
        });
      }
      if (path.endsWith('reindexes/preview')) {
        return jsonResponse({
          'corpus_sha256': hash,
          'expected_count': 12,
          'embed_count': 0,
          'copy_count': 12,
          'planned_calls': 0,
          'batch_size': 128,
          'space': {},
        });
      }
      if (path.endsWith('/tests')) {
        return jsonResponse({'id': jId, 'status': 'QUEUED'}, status: 202);
      }
      if (path.endsWith('/reindexes')) {
        return jsonResponse({
          'id': jId,
          'index_id': iId,
          'status': 'QUEUED',
        }, status: 202);
      }
      return jsonResponse({
        'id': path.endsWith('provider-versions') ? pId : cId,
        'status': 'DRAFT',
      }, status: 201);
    }
    if (path.endsWith('/impact')) {
      return jsonResponse(
        envelope({
          'target_id': path.split('/')[3],
          'action': r.queryParameters['action'],
          'counts': {
            'learner_jobs': 1,
            'plans': 2,
            'admin_jobs': 0,
            'total': 3,
          },
          'confirmation_token': 'SYNTHETIC-safe-token',
          'etag': 'operation-head:2',
          'expires_at': 4102444800,
        }),
      );
    }
    if (path.endsWith('operation-configs/current')) {
      return jsonResponse(
        envelope({
          'current': noCurrent ? null : configJson,
          'state': noCurrent ? 'NO_ACTIVE_CONFIG' : 'ACTIVE',
          'etag': 'operation-head:2',
        }),
      );
    }
    if (path.endsWith('policies/current')) {
      return jsonResponse(
        envelope({
          'policies': {
            'security_id': providerPolicyReady
                ? {
                    'status': 'AVAILABLE',
                    'signature': 'VALID',
                    'ref': {
                      'id': sId,
                      'version': 1,
                      'sha256': hash,
                      'environment': 'test_ui',
                    },
                    'limits': providerLimits,
                  }
                : null,
            'test_budget_id': null,
          },
          'policy_epoch': 1,
          'environment': 'test_ui',
        }),
      );
    }
    if (path.endsWith('readiness')) {
      return jsonResponse(
        envelope({
          'control_plane_ready': false,
          'blockers': [
            'A6_LIVE_ACCEPTANCE_REQUIRED',
            'POLICY_BOOTSTRAP_REQUIRED',
          ],
          'gates': [
            {
              'name': 'live_compatibility',
              'status': 'NOT_RUN',
              'reason': 'A6_AUTHORIZATION_REQUIRED',
            },
          ],
        }),
      );
    }
    if (path.endsWith('/providers')) {
      return jsonResponse(
        envelope({
          'items': empty ? [] : [providerJson],
          'next_cursor': null,
        }),
      );
    }
    if (path.endsWith('/operation-configs')) {
      return jsonResponse(
        envelope({
          'items': empty ? [] : [configJson],
          'next_cursor': null,
        }),
      );
    }
    if (path.endsWith('/indexes')) {
      return jsonResponse({
        'items': empty ? [] : [indexJson],
      });
    }
    if (path.contains('/provider-versions/')) {
      return jsonResponse(envelope({'provider': providerJson}));
    }
    if (path.contains('/operation-configs/')) {
      return jsonResponse(envelope({'configuration': configJson}));
    }
    if (path.endsWith('/sources')) {
      return jsonResponse({
        'items': [
          {
            'source_version_id': sId,
            'source_checksum': hash,
            'expected_count': 12,
          },
        ],
      });
    }
    if (path.contains('/indexes/')) return jsonResponse(indexJson);
    if (path.contains('/reindexes/')) {
      return jsonResponse({
        'id': jId,
        'index_id': iId,
        'status': 'SUCCEEDED',
        'provider_calls': 0,
        'usage_known': true,
      });
    }
    if (path.contains('/jobs/')) {
      return jsonResponse(
        envelope({
          'job': {
            'id': jId,
            'status': 'FAILED',
            'result_code': 'synthetic_contract_only',
            'evidence_class': 'LIVE_COMPATIBILITY',
            'deadline_at': '2026-12-15T00:00:30Z',
            'reserved_units': 1,
            'unit_definition_id': 'BOUNDED_PROVIDER_PROBE_V1',
          },
        }),
      );
    }
    return jsonResponse({
      'detail': {'code': 'fixture_unknown_path'},
    }, status: 404);
  }
}
