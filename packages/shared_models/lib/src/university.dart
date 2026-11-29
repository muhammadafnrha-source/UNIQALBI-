// lib/src/university.dart
class University {
  final String id;
  final String name;
  final String slug;
  final String? logoUrl;
  final String? bannerUrl;
  final String? description;
  final String status;
  final List<String> emailDomains;
  const University({
    required this.id,
    required this.name,
    required this.slug,
    this.logoUrl,
    this.bannerUrl,
    this.description,
    this.status = 'active',
    this.emailDomains = const [],
  });

  factory University.fromJson(Map<String, dynamic> json) => University(
        id: json['id'] as String,
        name: json['name'] as String,
        slug: json['slug'] as String? ?? '',
        logoUrl: json['logoUrl'] as String?,
        bannerUrl: json['bannerUrl'] as String?,
        description: json['description'] as String?,
        status: json['status'] as String? ?? 'active',
        emailDomains: (json['emailDomains'] as List?)?.cast<String>() ?? const [],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'slug': slug,
        'logoUrl': logoUrl,
        'bannerUrl': bannerUrl,
        'description': description,
        'status': status,
        'emailDomains': emailDomains,
      };
}
