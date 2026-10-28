import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pos_api_client.dart';
import 'pos_controller.dart';
import 'pos_models.dart';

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
    return DiscountState(presets: await api.fetchDiscountPresets());
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }
}

/// Hasil perhitungan diskon otomatis dari server untuk isi keranjang saat ini.
class DiscountQuote {
  const DiscountQuote({
    required this.subtotal,
    required this.discount,
    required this.serviceCharge,
    required this.tax,
    required this.roundingAdjustment,
    required this.total,
    required this.presets,
  });

  factory DiscountQuote.fromJson(Map<String, dynamic> quote) {
    // Validasi ulang memakai kebijakan yang sama dengan checkout.
    final bill = PosBillBreakdown.fromQuote(
      subtotal: quote['subtotal'] as int,
      discount: quote['discount'] as int,
      serviceCharge: quote['serviceCharge'] as int,
      tax: quote['tax'] as int,
      roundingAdjustment: quote['roundingAdjustment'] as int,
      total: quote['total'] as int,
    );
    final presets = quote['appliedPresets'];
    return DiscountQuote(
      subtotal: bill.subtotal,
      discount: bill.discount,
      serviceCharge: bill.serviceCharge,
      tax: bill.tax,
      roundingAdjustment: bill.roundingAdjustment,
      total: bill.total,
      presets: presets is List
          ? presets
              .map((preset) => Map<String, dynamic>.from(preset as Map))
              .toList(growable: false)
          : const [],
    );
  }

  final int subtotal;
  final int discount;
  final int serviceCharge;
  final int tax;
  final int roundingAdjustment;
  final int total;
  final List<Map<String, dynamic>> presets;

  PosBillBreakdown get bill => PosBillBreakdown.fromQuote(
        subtotal: subtotal,
        discount: discount,
        serviceCharge: serviceCharge,
        tax: tax,
        roundingAdjustment: roundingAdjustment,
        total: total,
      );
}

/// Sidik jari keranjang. Provider harga ini stabil selama isi keranjang tidak
/// berubah, sehingga sinkronisasi riwayat tidak memicu permintaan quote baru.
final cartQuoteKeyProvider = Provider.autoDispose<String>((ref) {
  final pos = ref.watch(posControllerProvider).value ?? const PosState();
  if (!pos.usesServerCatalog || !pos.isOnline || pos.cart.isEmpty) return '';
  final lines = pos.cart.map((line) {
    final options = line.options.map((option) => option.id).toList()..sort();
    return '${line.product.id}:${line.sizeVariant?.id ?? ''}:'
        '${line.quantity}:${options.join(',')}';
  });
  return '${lines.join('|')}@${pos.subtotal}';
});

/// Quote diskon otomatis untuk keranjang aktif. Dipakai bersama oleh panel
/// kasir dan sheet checkout supaya angka yang terlihat selalu sama.
final discountQuoteProvider =
    FutureProvider.autoDispose<DiscountQuote?>((ref) async {
  if (ref.watch(cartQuoteKeyProvider).isEmpty) return null;
  final pos = ref.read(posControllerProvider).value ?? const PosState();
  final quote = await ref.read(posApiClientProvider).quoteDiscount(
        pos.cart
            .map((line) => <String, Object?>{
                  'productId': line.product.id,
                  'quantity': line.quantity,
                  'modifierIds':
                      line.options.map((option) => option.id).toList(),
                  if (line.sizeVariant != null)
                    'sizeVariantId': line.sizeVariant!.id,
                })
            .toList(growable: false),
      );
  return DiscountQuote.fromJson(quote);
});
