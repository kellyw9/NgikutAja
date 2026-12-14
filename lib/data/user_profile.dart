import 'package:cloud_firestore/cloud_firestore.dart' show DocumentSnapshot;

/// Cetakan data profil di Firestore: users/{uid}
class UserProfile {
  const UserProfile({required this.uid, required this.name, required this.email, required this.handle, required this.bio, this.interests, this.photo});
  final String uid, name, email, handle, bio;

  /// Alamat foto profil (Cloudinary). Null = avatar inisial.
  final String? photo;

  /// Minat liburan. Null kalau profil dibuat sebelum minat disimpan di server.
  final Set<String>? interests;

  factory UserProfile.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final interests = d['interests'];
    final photo = d['photo'];
    return UserProfile(
      uid: doc.id,
      name: d['name'] as String? ?? 'Tanpa Nama',
      email: d['email'] as String? ?? '',
      handle: d['handle'] as String? ?? '',
      bio: d['bio'] as String? ?? '',
      interests: interests is List ? interests.whereType<String>().toSet() : null,
      photo: photo is String && photo.startsWith('https://') ? photo : null,
    );
  }
}
