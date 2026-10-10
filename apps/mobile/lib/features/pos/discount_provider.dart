import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pos_api_client.dart';

class DiscountState {
  const DiscountState(
      {this.presets = const [], this.isLoading = false, this.error});

  final List<Map<String, dynamic>> presets;
  final bool isLoading;
  final String? error;
}

final discountPresetsProvider =
    AsyncNotifierProvider<DiscountPresetsController, DiscountState>(
  DiscountPresetsController.new,
);

class DiscountPresetsController extends AsyncNotifier<DiscountState> {
  @override
  Future<DiscountState> build() async {
    final api = ref.read(posApiClientProvider);
    if (api.isOfflineSession) {
      return const DiscountState(error: 'Diskon memerlukan koneksi server.');
    }
    return DiscountState(presets: await api.fetchDiscountPresets());
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }
}
