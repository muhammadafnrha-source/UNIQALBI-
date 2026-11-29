// apps/student_app/lib/services/jobs_service.dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/local/cache_providers.dart';
import '../data/local/offline_cache.dart';
import '../utils/app_helpers.dart';

final jobsServiceProvider = Provider<JobsService>((ref) {
  return JobsService(ref.watch(offlineCacheProvider));
});

final jobListingsProvider = FutureProvider.family<List<Map<String, dynamic>>,
    ({String universityId, String? category, String? type})>((ref, query) {
  return ref.watch(jobsServiceProvider).getJobs(
        universityId: query.universityId.isEmpty ? null : query.universityId,
        category: query.category,
        type: query.type,
      );
});

class JobsService {
  final OfflineCache _cache;
  JobsService(this._cache);

  Future<List<Map<String, dynamic>>> getJobs({String? universityId, String? category, String? type}) =>
      _cache.readList(
        '/api/jobs',
        query: {
          if (universityId != null) 'universityId': universityId,
          if (category != null) 'category': category,
          if (type != null) 'type': type,
        },
      );

  Future<Map<String, dynamic>> apply(String jobId, {required String cvUrl, String? coverLetter}) async {
    try {
      return await _cache.write(
        'POST',
        '/api/jobs/${Uri.encodeComponent(jobId)}/apply',
        body: jobApplicationPayload(
          jobId: jobId,
          cvUrl: cvUrl,
          coverLetter: coverLetter ?? '',
        ),
      );
    } on WriteQueuedException catch (e) {
      return {'queued': true, 'queueId': e.queueId};
    }
  }

  Future<List<Map<String, dynamic>>> getApplications() => _cache.readList('/api/jobs/applications');
}
