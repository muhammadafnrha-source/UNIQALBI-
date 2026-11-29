// apps/student_app/lib/services/jobs_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';

final jobsServiceProvider = Provider<JobsService>((ref) {
  return JobsService(ref.watch(offlineCacheProvider));
});

class JobsService {
  final OfflineCache _cache;
  JobsService(this._cache);

  Future<List<Map<String, dynamic>>> getJobs({String? universityId, String? category}) => _cache.readList(
        '/api/jobs',
        query: {
          if (universityId != null) 'universityId': universityId,
          if (category != null) 'category': category,
        },
      );

  Future<Map<String, dynamic>> apply(String jobId, {required String cvUrl, String? coverLetter}) async {
    try {
      return await _cache.write('POST', '/api/jobs/$jobId/apply', body: {
        'cvUrl': cvUrl,
        'coverLetter': coverLetter,
      });
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  Future<List<Map<String, dynamic>>> getApplications() => _cache.readList('/api/jobs/applications');
}
