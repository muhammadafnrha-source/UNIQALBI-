// lib/src/user.dart
class AppUser {
  final String id;
  final String email;
  final String? displayName;
  final String? photoUrl;
  final String role;
  final String? universityId;
  final String? campusId;
  final String? facultyId;
  final String? departmentId;
  final String? degreeProgrammeId;
  final String? studentId;
  final String? academicYear;
  final String status;
  final String verificationStatus;

  const AppUser({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
    this.role = 'student',
    this.universityId,
    this.campusId,
    this.facultyId,
    this.departmentId,
    this.degreeProgrammeId,
    this.studentId,
    this.academicYear,
    this.status = 'active',
    this.verificationStatus = 'unverified',
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        email: json['email'] as String,
        displayName: json['displayName'] as String?,
        photoUrl: json['photoUrl'] as String?,
        role: json['role'] as String? ?? 'student',
        universityId: json['universityId'] as String?,
        campusId: json['campusId'] as String?,
        facultyId: json['facultyId'] as String?,
        departmentId: json['departmentId'] as String?,
        degreeProgrammeId: json['degreeProgrammeId'] as String?,
        studentId: json['studentId'] as String?,
        academicYear: json['academicYear'] as String?,
        status: json['status'] as String? ?? 'active',
        verificationStatus: json['verificationStatus'] as String? ?? 'unverified',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'displayName': displayName,
        'photoUrl': photoUrl,
        'role': role,
        'universityId': universityId,
        'campusId': campusId,
        'facultyId': facultyId,
        'departmentId': departmentId,
        'degreeProgrammeId': degreeProgrammeId,
        'studentId': studentId,
        'academicYear': academicYear,
        'status': status,
        'verificationStatus': verificationStatus,
      };
}
