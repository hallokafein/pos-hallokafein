import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/motion.dart';
import 'pos_controller.dart';
import 'pos_api_client.dart';
import 'pos_models.dart';
import 'rupiah_input_formatter.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _amountController = TextEditingController();
  PaymentMethod _method = PaymentMethod.cash;
  bool _saving = false;
  String? _error;
  Map<String, dynamic>? _discountQuote;
  int? _quotedSubtotal;
  String? _quotedCartFingerprint;
  int _quoteRevision = 0;
  bool _quoteLoading = false;
  String? _scheduledQuoteFingerprint;
  String? _failedQuoteFingerprint;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<PosState>>(posControllerProvider, (previous, next) {
      final nextPos = next.value;
      if (nextPos?.isOnline == true && previous?.value?.isOnline != true) {
        _failedQuoteFingerprint = null;
      }
      final fingerprint = nextPos == null ? null : _cartFingerprint(nextPos);
      if (nextPos != null &&
          nextPos.usesServerCatalog &&
          fingerprint != _quotedCartFingerprint &&
          !_quoteLoading) {
        _scheduleDiscountQuote(nextPos);
      }
    });
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    _scheduleDiscountQuote(pos);
    final amountReceived = parseRupiahInput(_amountController.text) ?? 0;
    final quote = _discountQuote;
    final quoteMatchesCart = quote != null &&
        _quotedCartFingerprint == _cartFingerprint(pos) &&
        quote['subtotal'] == pos.subtotal &&
        quote['appliedPresets'] is List;
    final discountReady = !pos.usesServerCatalog ||
        (quoteMatchesCart && !_quoteLoading && pos.isOnline);
    final bill = pos.usesServerCatalog && quoteMatchesCart
        ? PosBillBreakdown.fromQuote(
            subtotal: quote['subtotal'] as int,
            discount: quote['discount'] as int,
            serviceCharge: quote['serviceCharge'] as int,
            tax: quote['tax'] as int,
            roundingAdjustment: quote['roundingAdjustment'] as int,
            total: quote['total'] as int,
          )
        : pos.bill;
    final total = bill.total;
    final change = amountReceived - total;
    final cashValid = _method != PaymentMethod.cash || amountReceived >= total;
    final compact = MediaQuery.sizeOf(context).width < 600;

    return LayoutBuilder(builder: (context, constraints) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: constraints.maxHeight),
        child: Container(
          decoration: BoxDecoration(
            color: AppPalette.surface,
            border: Border.all(color: AppPalette.line),
            borderRadius: compact ? BorderRadius.zero : BorderRadius.zero,
            boxShadow: [
              BoxShadow(
                color: AppPalette.ink.withValues(alpha: .12),
                blurRadius: 24,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          child: SafeArea(
            top: !compact,
            child: Padding(
              padding: EdgeInsets.fromLTRB(compact ? 20 : 25, compact ? 8 : 22,
                  compact ? 20 : 25, compact ? 17 : 22),
              child: Column(
                mainAxisSize: MainAxisSize.max,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (compact)
                    Center(
                        child: Container(
                            width: 37,
                            height: 4,
                            margin: const EdgeInsets.only(bottom: 13),
                            decoration: BoxDecoration(
                                color: AppPalette.lineStrong,
                                borderRadius: BorderRadius.zero))),
                  Row(children: [
                    IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_rounded),
                        tooltip: 'Kembali ke keranjang'),
                    const SizedBox(width: 4),
                    const Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('Pesanan',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 20,
                                  letterSpacing: -.4)),
                          SizedBox(height: 2),
                          Text('Atur item dan pembayaran sebelum selesai',
                              style: TextStyle(
                                  color: AppPalette.inkFaint, fontSize: 11))
                        ]))
                  ]),
                  const SizedBox(height: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _receiptCard(
                            pos,
                            bill: bill,
                            quoteMatchesCart: quoteMatchesCart,
                          ),
                          const SizedBox(height: 10),
                          _automaticDiscountSummary(
                            pos,
                            quoteMatchesCart: quoteMatchesCart,
                          ),
                          const SizedBox(height: 17),
                          const Text('PILIH METODE',
                              style: TextStyle(
                                  color: AppPalette.inkFaint,
                                  fontSize: 9,
                                  letterSpacing: 1.1,
                                  fontWeight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          Row(children: [
                            Expanded(
                                child: _PaymentChoice(
                                    selected: _method == PaymentMethod.cash,
                                    icon: Icons.payments_outlined,
                                    title: 'Tunai',
                                    onTap: () => setState(() {
                                          _method = PaymentMethod.cash;
                                          _error = null;
                                        }))),
                            const SizedBox(width: 9),
                            Expanded(
                                child: _PaymentChoice(
                                    selected: _method == PaymentMethod.qris,
                                    icon: Icons.qr_code_2_rounded,
                                    title: 'QRIS',
                                    onTap: () => setState(() {
                                          _method = PaymentMethod.qris;
                                          _error = null;
                                        })))
                          ]),
                          if (_method == PaymentMethod.qris)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'QRIS hanya dicatat sebagai metode. Pastikan pembayaran berhasil di aplikasi merchant; aplikasi ini tidak memverifikasi transaksi.',
                                key: ValueKey('qris-manual-payment-note'),
                                style: TextStyle(
                                  color: AppPalette.inkFaint,
                                  fontSize: 10,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          AnimatedSize(
                            duration: MotionDuration.resolve(
                                context, MotionDuration.enter),
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.topCenter,
                            child: _method == PaymentMethod.cash
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const SizedBox(height: 16),
                                      const Text('UANG DITERIMA',
                                          style: TextStyle(
                                              color: AppPalette.inkFaint,
                                              fontSize: 9,
                                              letterSpacing: 1.1,
                                              fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 7),
                                      TextField(
                                        controller: _amountController,
                                        autofocus: !compact,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [
                                          RupiahInputFormatter()
                                        ],
                                        onChanged: (_) => setState(() {
                                          _error = null;
                                        }),
                                        decoration: InputDecoration(
                                          prefixText: 'Rp ',
                                          hintText: 'Masukkan nominal',
                                          suffixIcon: IconButton(
                                              onPressed: () {
                                                _amountController.clear();
                                                setState(() {});
                                              },
                                              icon: const Icon(
                                                  Icons.backspace_outlined,
                                                  size: 18),
                                              tooltip: 'Hapus nominal'),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                          spacing: 7,
                                          runSpacing: 7,
                                          children: [
                                            _QuickAmount(
                                                label: 'Uang pas',
                                                onTap: () => _setAmount(total)),
                                            for (final amount
                                                in _quickAmounts(total))
                                              _QuickAmount(
                                                  label: formatRupiah(amount),
                                                  onTap: () =>
                                                      _setAmount(amount)),
                                          ]),
                                      const SizedBox(height: 12),
                                      AnimatedContainer(
                                        duration: MotionDuration.resolve(
                                            context, MotionDuration.state),
                                        curve: Curves.easeOutCubic,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 13, vertical: 12),
                                        decoration: BoxDecoration(
                                            color:
                                                cashValid && amountReceived > 0
                                                    ? AppPalette.successBg
                                                    : AppPalette.surface,
                                            borderRadius: BorderRadius.zero,
                                            border: Border.all(
                                                color: cashValid &&
                                                        amountReceived > 0
                                                    ? const Color(0xffc9e0d1)
                                                    : AppPalette.line)),
                                        child: Row(children: [
                                          Expanded(
                                              child: Text(
                                                  amountReceived < total
                                                      ? 'Kurang ${formatRupiah(total - amountReceived)}'
                                                      : 'Kembalian',
                                                  style: const TextStyle(
                                                      color: AppPalette.inkSoft,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600))),
                                          AnimatedSwitcher(
                                            duration: MotionDuration.resolve(
                                                context, MotionDuration.state),
                                            transitionBuilder:
                                                (child, animation) =>
                                                    FadeTransition(
                                              opacity: animation,
                                              child: SlideTransition(
                                                position: Tween<Offset>(
                                                  begin: const Offset(0, .12),
                                                  end: Offset.zero,
                                                ).animate(animation),
                                                child: child,
                                              ),
                                            ),
                                            child: Text(
                                              amountReceived < total
                                                  ? '—'
                                                  : formatRupiah(change),
                                              key: ValueKey(
                                                  '${amountReceived < total ? 'under' : 'change'}-$change'),
                                              style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 15,
                                                  color: amountReceived < total
                                                      ? AppPalette.inkFaint
                                                      : AppPalette.success),
                                            ),
                                          ),
                                        ]),
                                      ),
                                    ],
                                  )
                                : const SizedBox.shrink(),
                          ),
                          AnimatedSwitcher(
                            duration: MotionDuration.resolve(
                                context, MotionDuration.state),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                              opacity: animation,
                              child: SizeTransition(
                                sizeFactor: animation,
                                alignment: Alignment.topCenter,
                                child: child,
                              ),
                            ),
                            child: _error == null
                                ? const SizedBox.shrink()
                                : Padding(
                                    key: ValueKey(_error),
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Text(_error!,
                                        style: const TextStyle(
                                            color: AppPalette.danger,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600)),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!compact) const SizedBox(height: 12),
                  if (!compact)
                    _summaryAndSubmit(pos, cashValid, discountReady),
                  if (compact) ...[
                    const SizedBox(height: 13),
                    _summaryAndSubmit(pos, cashValid, discountReady),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _automaticDiscountSummary(
    PosState pos, {
    required bool quoteMatchesCart,
  }) {
    if (!pos.usesServerCatalog) return const SizedBox.shrink();
    if (!pos.isOnline) {
      return const Text('Diskon otomatis perlu koneksi ke server.',
          key: ValueKey('discount-online-required'),
          style: TextStyle(fontSize: 11, color: AppPalette.inkFaint));
    }
    if (_quoteLoading) {
      return const LinearProgressIndicator(
          key: ValueKey('automatic-discount-loading'));
    }
    if (!quoteMatchesCart || _discountQuote == null) {
      return const Text('Menghitung diskon produk…',
          key: ValueKey('automatic-discount-pending'),
          style: TextStyle(fontSize: 11, color: AppPalette.inkFaint));
    }
    final presets = (_discountQuote!['appliedPresets'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    if (presets.isEmpty) {
      return const Text('Tidak ada diskon aktif untuk produk di keranjang.',
          key: ValueKey('automatic-discount-none'),
          style: TextStyle(fontSize: 11, color: AppPalette.inkFaint));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('DISKON OTOMATIS',
            style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
                color: AppPalette.inkFaint)),
        const SizedBox(height: 5),
        for (final preset in presets)
          Text(
            '${preset['name']} · potongan ${formatRupiah(preset['amount'] as int)}',
            key: ValueKey('automatic-discount-${preset['id']}'),
            style: const TextStyle(fontSize: 11, color: AppPalette.success),
          ),
      ],
    );
  }

  Widget _receiptCard(
    PosState pos, {
    required PosBillBreakdown bill,
    required bool quoteMatchesCart,
  }) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppPalette.surface,
          border: Border.all(color: AppPalette.line),
          borderRadius: BorderRadius.zero,
        ),
        child: Column(children: [
          Row(children: [
            const Expanded(
              child: Text('Item pesanan',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            ),
            Text('${pos.itemCount} item',
                style:
                    const TextStyle(color: AppPalette.inkFaint, fontSize: 10)),
          ]),
          const Divider(height: 21),
          for (final line in pos.cart)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${line.quantity}× ${line.product.name}',
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w600)),
                        if (line.sizeVariant != null ||
                            line.options.isNotEmpty)
                          Text(
                            [
                              if (line.sizeVariant != null)
                                line.sizeVariant!.name,
                              ...line.options.map((option) => option.name),
                            ].join(' · '),
                            style: const TextStyle(
                                fontSize: 9, color: AppPalette.inkFaint),
                          ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(formatRupiah(line.lineTotal),
                          style: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 3),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          key: ValueKey('checkout-decrease-${line.id}'),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 28, height: 28),
                          padding: EdgeInsets.zero,
                          tooltip: 'Kurangi jumlah ${line.product.name}',
                          onPressed: () => ref
                              .read(posControllerProvider.notifier)
                              .changeQuantity(line.id, -1),
                          icon: const Icon(Icons.remove, size: 15),
                        ),
                        SizedBox(
                          key: ValueKey('checkout-quantity-${line.id}'),
                          width: 20,
                          child: Text('${line.quantity}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w800)),
                        ),
                        IconButton(
                          key: ValueKey('checkout-increase-${line.id}'),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 28, height: 28),
                          padding: EdgeInsets.zero,
                          tooltip: 'Tambah jumlah ${line.product.name}',
                          onPressed: () => ref
                              .read(posControllerProvider.notifier)
                              .changeQuantity(line.id, 1),
                          icon: const Icon(Icons.add, size: 15),
                        ),
                        IconButton(
                          key: ValueKey('checkout-remove-${line.id}'),
                          visualDensity: VisualDensity.compact,
                          constraints: const BoxConstraints.tightFor(
                              width: 28, height: 28),
                          padding: EdgeInsets.zero,
                          tooltip: 'Hapus ${line.product.name}',
                          onPressed: () => ref
                              .read(posControllerProvider.notifier)
                              .removeLine(line.id),
                          icon: const Icon(Icons.delete_outline, size: 15),
                        ),
                      ]),
                    ],
                  ),
                ],
              ),
            ),
          const Divider(height: 14),
          _BillRow(label: 'Subtotal', value: formatRupiah(bill.subtotal)),
          const SizedBox(height: 6),
          _BillRow(
              label: pos.usesServerCatalog
                  ? 'Diskon otomatis'
                  : 'Diskon (${PosBillBreakdown.discountPercent}%)',
              value: formatRupiah(-bill.discount)),
          const SizedBox(height: 6),
          _BillRow(
              label: 'Pajak (${PosBillBreakdown.taxPercent}%)',
              value: formatRupiah(bill.tax)),
          if (bill.roundingAdjustment != 0) ...[
            const SizedBox(height: 6),
            _BillRow(
              label: 'Pembulatan',
              value: formatRupiah(bill.roundingAdjustment),
            ),
          ],
          const Divider(height: 17),
          Row(children: [
            const Expanded(
              child: Text('Total tagihan',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            ),
            Text(formatRupiah(bill.total),
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                    color: AppPalette.roast)),
          ]),
        ]),
      );

  Widget _summaryAndSubmit(PosState pos, bool cashValid, bool discountReady) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                  color: AppPalette.surface, borderRadius: BorderRadius.zero),
              child: Row(children: [
                const Icon(Icons.wifi_off_rounded,
                    size: 14, color: AppPalette.inkFaint),
                const SizedBox(width: 7),
                Expanded(
                    child: Text(
                        pos.isOnline
                            ? 'Checkout dikirim langsung ke server'
                            : 'Checkout terkunci · koneksi server wajib',
                        style: const TextStyle(
                            color: AppPalette.inkFaint, fontSize: 10))),
                const Icon(Icons.storage_rounded,
                    size: 13, color: AppPalette.inkFaint)
              ])),
          const SizedBox(height: 9),
          SizedBox(
              width: double.infinity,
              height: 49,
              child: FilledButton.icon(
                onPressed: !_saving &&
                        cashValid &&
                        pos.cart.isNotEmpty &&
                        discountReady
                    ? _submit
                    : null,
                icon: AnimatedSwitcher(
                  duration:
                      MotionDuration.resolve(context, MotionDuration.press),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: _saving
                      ? const SizedBox(
                          key: ValueKey('saving'),
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(
                          Icons.check_rounded,
                          key: ValueKey('ready'),
                          size: 18,
                        ),
                ),
                label: AnimatedSwitcher(
                  duration:
                      MotionDuration.resolve(context, MotionDuration.state),
                  child: Text(
                    _saving
                        ? 'Mengirim…'
                        : _method == PaymentMethod.qris
                            ? 'Kirim QRIS ke server'
                            : 'Selesaikan di server',
                    key: ValueKey('$_saving-${_method.name}'),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.roast,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: AppPalette.lineStrong,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero)),
              )),
        ],
      );

  Future<void> _submit() async {
    final amount = parseRupiahInput(_amountController.text);
    if (_method == PaymentMethod.cash && amount == null) {
      setState(() => _error = 'Masukkan uang yang diterima.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final latestPos =
          ref.read(posControllerProvider).value ?? const PosState();
      if (latestPos.usesServerCatalog &&
          (ref.read(posApiClientProvider).isOfflineSession ||
              !latestPos.isOnline ||
              _quotedSubtotal != latestPos.subtotal ||
              _quotedCartFingerprint != _cartFingerprint(latestPos) ||
              _discountQuote == null)) {
        throw StateError(
            'Diskon otomatis perlu koneksi dan hitung ulang sebelum checkout.');
      }
      final order = await completeOrder(
        ref: ref,
        method: _method,
        amountReceived: _method == PaymentMethod.cash ? amount : null,
        discountPresetId: latestPos.usesServerCatalog ? 'automatic' : null,
        discountAmount: _discountQuote?['discount'] as int? ?? 0,
      );
      if (!mounted || order == null) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CompletedOrderReceiptDialog(order: order),
      );
      if (mounted) Navigator.of(context).pop(order);
    } on DioException catch (error) {
      if (mounted) {
        final code = error.response?.statusCode;
        setState(() => _error = code == null
            ? 'Status pesanan belum diketahui. Keranjang tetap aman; coba ulang agar server memeriksa kunci yang sama.'
            : code == 409
                ? (error.response?.data is Map &&
                        (error.response?.data as Map)['message'] is String
                    ? (error.response?.data as Map)['message'] as String
                    : 'Stok tidak mencukupi atau harga berubah. Keranjang tetap aman.')
                : 'Server menolak pesanan (HTTP $code). Keranjang tetap aman.');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error =
            'Pesanan belum dikonfirmasi server. Keranjang tetap aman. $error');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _cartFingerprint(PosState pos) => pos.cart
      .map((line) =>
          '${line.product.id}:${line.sizeVariant?.id ?? ''}:${line.quantity}:${(line.options.map((option) => option.id).toList()..sort()).join(',')}')
      .join('|');

  void _scheduleDiscountQuote(PosState pos) {
    if (!pos.usesServerCatalog || !pos.isOnline || _quoteLoading) {
      return;
    }
    final fingerprint = _cartFingerprint(pos);
    if (_failedQuoteFingerprint != null &&
        _failedQuoteFingerprint != fingerprint) {
      _failedQuoteFingerprint = null;
    }
    if (fingerprint == _quotedCartFingerprint ||
        fingerprint == _scheduledQuoteFingerprint ||
        fingerprint == _failedQuoteFingerprint) {
      return;
    }
    _scheduledQuoteFingerprint = fingerprint;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scheduledQuoteFingerprint == fingerprint) {
        _scheduledQuoteFingerprint = null;
      }
      final currentPos = ref.read(posControllerProvider).value;
      if (currentPos == null) return;
      if (_cartFingerprint(currentPos) != fingerprint) {
        _scheduleDiscountQuote(currentPos);
        return;
      }
      if (currentPos.usesServerCatalog &&
          currentPos.isOnline &&
          !_quoteLoading &&
          _quotedCartFingerprint != fingerprint) {
        _requestDiscountQuote(currentPos);
      }
    });
  }

  Future<void> _requestDiscountQuote(PosState pos) async {
    final subtotal = pos.subtotal;
    final fingerprint = _cartFingerprint(pos);
    final lines = pos.cart
        .map((line) => <String, Object?>{
              'productId': line.product.id,
              'quantity': line.quantity,
              'modifierIds': line.options.map((option) => option.id).toList(),
              if (line.sizeVariant != null)
                'sizeVariantId': line.sizeVariant!.id,
            })
        .toList(growable: false);
    final revision = ++_quoteRevision;
    _scheduledQuoteFingerprint = null;
    setState(() {
      _quoteLoading = true;
      _discountQuote = null;
      _quotedSubtotal = null;
      _quotedCartFingerprint = null;
    });
    try {
      final quote = await ref.read(posApiClientProvider).quoteDiscount(lines);
      if (!mounted || revision != _quoteRevision) return;
      final currentPos = ref.read(posControllerProvider).value;
      if (currentPos == null || _cartFingerprint(currentPos) != fingerprint) {
        if (mounted) {
          setState(() => _quoteLoading = false);
          if (currentPos != null) _scheduleDiscountQuote(currentPos);
        }
        return;
      }
      _failedQuoteFingerprint = null;
      setState(() {
        _discountQuote = quote;
        _quotedSubtotal = subtotal;
        _quotedCartFingerprint = fingerprint;
        _quoteLoading = false;
      });
    } catch (error) {
      if (!mounted || revision != _quoteRevision) return;
      _failedQuoteFingerprint = fingerprint;
      setState(() {
        _discountQuote = null;
        _quotedSubtotal = null;
        _quotedCartFingerprint = null;
        _quoteLoading = false;
        _error =
            'Diskon otomatis tidak tersedia; pesanan belum dikirim. $error';
      });
    }
  }

  void _setAmount(int amount) {
    _amountController.value = TextEditingValue(
      text: formatRupiahInput(amount.toString()),
      selection: TextSelection.collapsed(
        offset: formatRupiahInput(amount.toString()).length,
      ),
    );
    setState(() {});
  }

  List<int> _quickAmounts(int total) {
    final values = <int>{};
    for (final step in [5000, 10000, 20000, 50000, 100000]) {
      final rounded = ((total + step - 1) ~/ step) * step;
      if (rounded > total) values.add(rounded);
      if (values.length == 2) {
        break;
      }
    }
    return values.toList();
  }
}

Future<PosOrder?> completeOrder({
  required WidgetRef ref,
  required PaymentMethod method,
  int? amountReceived,
  String? discountPresetId,
  int discountAmount = 0,
}) async {
  final pos = ref.read(posControllerProvider).value ?? const PosState();
  if (pos.cart.isEmpty ||
      (method == PaymentMethod.cash &&
          (amountReceived == null ||
              amountReceived <
                  PosBillBreakdown.fromSubtotal(
                    pos.subtotal,
                    discount: discountAmount,
                  ).total))) {
    return null;
  }
  final controller = ref.read(posControllerProvider.notifier);
  final order = await controller.checkout(
    method: method,
    amountReceived: method == PaymentMethod.cash ? amountReceived : null,
    discountPresetId: discountPresetId,
    discountAmount: discountAmount,
  );
  if (order == null) {
    throw StateError('Order could not be saved after receipt confirmation.');
  }
  await controller.markCompleted(order);
  return order;
}

Future<PosOrder?> completeOrderAndShowReceipt({
  required BuildContext context,
  required WidgetRef ref,
  required PaymentMethod method,
  int? amountReceived,
  String? discountPresetId,
  int discountAmount = 0,
}) async {
  final order = await completeOrder(
    ref: ref,
    method: method,
    amountReceived: amountReceived,
    discountPresetId: discountPresetId,
    discountAmount: discountAmount,
  );
  if (order == null || !context.mounted) return order;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CompletedOrderReceiptDialog(order: order),
  );
  return order;
}

class CompletedOrderReceiptDialog extends StatelessWidget {
  const CompletedOrderReceiptDialog({
    super.key,
    required this.order,
  });

  final PosOrder order;

  @override
  Widget build(BuildContext context) {
    final isCash = order.paymentMethod == PaymentMethod.cash;
    return AlertDialog(
      title: const Text('Struk pesanan'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppPalette.surface,
              border: Border.all(color: AppPalette.line),
              borderRadius: BorderRadius.zero,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('HALLO.KAFEIN',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1)),
                const SizedBox(height: 3),
                Text(isCash ? 'STRUK PEMBAYARAN' : 'BUKTI PENCATATAN PESANAN',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppPalette.inkFaint,
                        fontSize: 9,
                        letterSpacing: 1)),
                const SizedBox(height: 5),
                Text('Pesanan #${order.id}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppPalette.inkFaint, fontSize: 9)),
                const Divider(height: 24),
                for (final line in order.lines)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${line.quantity}× ${line.name}',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                              if (line.options.isNotEmpty)
                                Text(
                                  line.options.join(' · '),
                                  style: const TextStyle(
                                      color: AppPalette.inkFaint, fontSize: 10),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(formatRupiah(line.total),
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                const Divider(height: 14),
                _BillRow(
                    label: 'Subtotal',
                    value: formatRupiah(order.subtotalAmount)),
                const SizedBox(height: 6),
                _BillRow(label: 'Diskon', value: formatRupiah(-order.discount)),
                const SizedBox(height: 6),
                _BillRow(label: 'Pajak', value: formatRupiah(order.tax)),
                if (order.roundingAdjustment != 0) ...[
                  const SizedBox(height: 6),
                  _BillRow(
                    label: 'Pembulatan',
                    value: formatRupiah(order.roundingAdjustment),
                  ),
                ],
                const Divider(height: 20),
                _BillRow(label: 'Total', value: formatRupiah(order.total)),
                const SizedBox(height: 7),
                _BillRow(
                    label: 'Pembayaran',
                    value: isCash ? 'Tunai' : 'QRIS · dicatat manual'),
                if (!isCash) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Belum diverifikasi oleh aplikasi. Periksa pembayaran di aplikasi merchant.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppPalette.inkFaint,
                      fontSize: 9,
                      height: 1.35,
                    ),
                  ),
                ],
                if (isCash) ...[
                  const SizedBox(height: 6),
                  _BillRow(
                      label: 'Diterima',
                      value: formatRupiah(order.amountReceived ?? 0)),
                  const SizedBox(height: 6),
                  _BillRow(
                      label: 'Kembalian',
                      value: formatRupiah(order.change ?? 0)),
                ],
                const SizedBox(height: 15),
                const Text('Terima kasih atas kunjungan Anda!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: AppPalette.inkSoft,
                        fontSize: 10,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text('Pesanan sudah selesai',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: AppPalette.success,
                        fontSize: 10,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('print-order-receipt'),
          onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Fitur cetak struk belum terhubung.'),
            ),
          ),
          icon: const Icon(Icons.print_outlined),
          label: const Text('Cetak struk'),
        ),
        FilledButton.icon(
          key: const ValueKey('done-order-receipt'),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.check_rounded),
          label: const Text('Done'),
        ),
      ],
    );
  }
}

class _BillRow extends StatelessWidget {
  const _BillRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(label,
                style:
                    const TextStyle(color: AppPalette.inkSoft, fontSize: 10))),
        Text(value,
            style: const TextStyle(
                color: AppPalette.inkSoft,
                fontSize: 10,
                fontWeight: FontWeight.w600))
      ]);
}

class _PaymentChoice extends StatelessWidget {
  const _PaymentChoice(
      {required this.selected,
      required this.icon,
      required this.title,
      required this.onTap});
  final bool selected;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MotionPressable(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        scale: .98,
        child: AnimatedContainer(
          duration: MotionDuration.resolve(context, MotionDuration.state),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
          decoration: BoxDecoration(
              color: selected ? AppPalette.crema : AppPalette.surface,
              border: Border.all(
                  color: selected ? AppPalette.roast : AppPalette.line,
                  width: selected ? 1.4 : 1),
              borderRadius: BorderRadius.zero),
          child: Row(children: [
            AnimatedContainer(
              duration: MotionDuration.resolve(context, MotionDuration.state),
              width: 29,
              height: 29,
              decoration: BoxDecoration(
                  color: selected ? Colors.white : AppPalette.surfaceSoft,
                  borderRadius: BorderRadius.zero),
              child: Icon(icon, size: 18, color: AppPalette.roast),
            ),
            const SizedBox(width: 7),
            Expanded(
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700))),
            if (selected) ...[
              const SizedBox(width: 4),
              const Icon(Icons.check_circle_rounded,
                  size: 15, color: AppPalette.roast)
            ]
          ]),
        ),
      );
}

class _QuickAmount extends StatelessWidget {
  const _QuickAmount({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ActionChip(
        onPressed: onTap,
        label: Text(label,
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600)),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        side: const BorderSide(color: AppPalette.line),
        backgroundColor: AppPalette.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      );
}
