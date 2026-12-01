import 'models.dart';

/// Fungsi untuk menentukan objek Creator (satu creator = satu objek yang sama).
typedef CreatorResolver = Creator Function(String id, Map<String, dynamic> data);

/// Kontrak sumber data itinerary. Implementasi Firestore ditambahkan nanti,
/// setelah Firebase tim siap di main.
abstract class ItineraryRepository {
  Future<List<Itinerary>> fetchPublished(CreatorResolver resolve);
  Future<Itinerary?> fetchOne(String id, CreatorResolver resolve);
  Future<void> save(Itinerary it);
}