import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/digest_repository.dart';
import '../domain/digest.dart';

/// Modern Riverpod, manual providers (no code generation).
///
/// Old style (StateNotifier) -> new style used here:
///   StateNotifier<AsyncValue<Digest>>  ->  AsyncNotifier<Digest>
///   StateNotifierProvider              ->  AsyncNotifierProvider
///   constructor sets initial state     ->  build() returns initial state
/// ref.watch / ref.read are unchanged.
final digestRepositoryProvider = Provider<DigestRepository>(
  (ref) => DigestRepository(),
);

class DigestController extends AsyncNotifier<Digest> {
  @override
  Future<Digest> build() => ref.read(digestRepositoryProvider).fetchLatest();

  /// Pull-to-refresh / AppBar refresh: regenerate on the backend.
  Future<void> regenerate() async {
    state = const AsyncLoading<Digest>();
    state = await AsyncValue.guard(
      () => ref.read(digestRepositoryProvider).regenerate(),
    );
  }

  /// Show an already-fetched digest (picked from history) without a
  /// network round-trip.
  void showDigest(Digest digest) => state = AsyncData<Digest>(digest);
}

final digestControllerProvider =
    AsyncNotifierProvider<DigestController, Digest>(DigestController.new);

/// Past digests for the history screen. autoDispose so reopening the
/// screen re-fetches instead of showing a stale list.
final digestHistoryProvider = FutureProvider.autoDispose<List<Digest>>(
  (ref) => ref.watch(digestRepositoryProvider).fetchHistory(),
);
