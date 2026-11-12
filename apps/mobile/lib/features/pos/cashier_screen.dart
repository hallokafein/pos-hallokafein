import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/motion.dart';
import 'discount_provider.dart';
import 'pos_controller.dart';
import 'pos_models.dart';
import 'pos_repository.dart';
import 'rupiah_input_formatter.dart';

class _CashierSelection {
  const _CashierSelection({required this.options, this.sizeVariant});

  final List<ModifierOption> options;
  final MenuSizeVariant? sizeVariant;
}

class CashierScreen extends ConsumerStatefulWidget {
  const CashierScreen({
    super.key,
    required this.onCheckout,
    required this.onCompleteOrder,
  });

  final VoidCallback onCheckout;
  final Future<PosOrder?> Function(PaymentMethod method, int? amountReceived)
      onCompleteOrder;

  @override
  ConsumerState<CashierScreen> createState() => _CashierScreenState();
}

class _CashierScreenState extends ConsumerState<CashierScreen> {
  String _category = 'Semua menu';
  String _query = '';
  final _cashReceivedController = TextEditingController();
  PaymentMethod _paymentMethod = PaymentMethod.cash;
  bool _completingOrder = false;
  String? _checkoutError;

  @override
  void dispose() {
    _cashReceivedController.dispose();
    super.dispose();
  }

  Future<void> _completeOrder(int total) async {
    final amount = parseRupiahInput(_cashReceivedController.text);
    if (_paymentMethod == PaymentMethod.cash &&
        (amount == null || amount < total)) {
      setState(() => _checkoutError =
          'Nominal tunai harus sama dengan atau lebih besar dari total.');
      return;
    }
    setState(() {
      _completingOrder = true;
      _checkoutError = null;
    });
    try {
      await widget.onCompleteOrder(
        _paymentMethod,
        _paymentMethod == PaymentMethod.cash ? amount : null,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _checkoutError =
            'Pesanan belum tersimpan. Keranjang tetap aman—coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _completingOrder = false);
    }
  }

  void _setCashReceived(int amount) {
    final text = formatRupiahInput(amount.toString());
    _cashReceivedController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() => _checkoutError = null);
  }

  @override
  Widget build(BuildContext context) {
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    final quoteState = ref.watch(discountQuoteProvider);
    final quote = quoteState.value;
    final bill = pos.usesServerCatalog && quote != null && !quoteState.isLoading
        ? quote.bill
        : pos.bill;
    final catalogProducts = ref.watch(menuProvider);
    final products = catalogProducts.where((product) {
      final matchesCategory =
          _category == 'Semua menu' || product.category == _category;
      final matchesQuery = _query.isEmpty ||
          '${product.name} ${product.description} ${product.category}'
              .toLowerCase()
              .contains(_query.toLowerCase());
      return matchesCategory && matchesQuery;
    }).toList();

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 900;
      return Column(
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  flex: wide ? 7 : 1,
                  child: _buildCatalog(
                    context,
                    products,
                    wide,
                    pos,
                    catalogProducts,
                  ),
                ),
                if (wide) ...[
                  const SizedBox(width: 18),
                  SizedBox(
                      width: 355, child: _buildCart(pos, bill, quoteState)),
                ],
              ],
            ),
          ),
          if (!wide)
            AnimatedSwitcher(
              duration: MotionDuration.resolve(context, MotionDuration.state),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, .18),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: pos.cart.isNotEmpty
                  ? _mobileCartBar(pos, bill)
                  : const SizedBox.shrink(),
            ),
        ],
      );
    });
  }

  Widget _buildCatalog(
    BuildContext context,
    List<Product> products,
    bool wide,
    PosState pos,
    List<Product> catalogProducts,
  ) {
    final categories = pos.usesServerCatalog
        ? [
            'Semua menu',
            ...catalogProducts.map((product) => product.category).toSet(),
          ]
        : demoCategories;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (wide) ...[
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Katalog menu',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.6)),
                    SizedBox(height: 4),
                    Text('Pilih minuman, lalu atur racikannya.',
                        style: TextStyle(
                            color: AppPalette.inkFaint, fontSize: 12)),
                  ],
                ),
              ),
              if (!pos.usesServerCatalog)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                      color: AppPalette.surface,
                      border: Border.all(color: AppPalette.line),
                      borderRadius: BorderRadius.zero),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle, size: 7, color: AppPalette.success),
                    SizedBox(width: 7),
                    Text('Menu contoh',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.inkSoft))
                  ]),
                ),
            ],
          ),
          const SizedBox(height: 19),
        ],
        _searchBox(),
        const SizedBox(height: 11),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (context, index) {
              final category = categories[index];
              final selected = _category == category;
              return AnimatedScale(
                scale: MediaQuery.disableAnimationsOf(context) || selected
                    ? 1
                    : .97,
                duration: MotionDuration.resolve(context, MotionDuration.state),
                curve: Curves.easeOutCubic,
                child: ChoiceChip(
                  label: Text(category),
                  selected: selected,
                  onSelected: (_) => setState(() => _category = category),
                  labelStyle: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? AppPalette.roast : AppPalette.inkSoft),
                  backgroundColor: AppPalette.surface,
                  selectedColor: AppPalette.crema,
                  side: BorderSide(
                      color:
                          selected ? const Color(0xffb7cabe) : AppPalette.line),
                  shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.zero),
                  showCheckmark: false,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 13),
        if (wide)
          Expanded(child: _productGrid(products, wide, pos))
        else if (products.isEmpty)
          SizedBox(
            height: 220,
            child: pos.usesServerCatalog && catalogProducts.isEmpty
                ? _emptyCatalog()
                : _emptySearch(),
          )
        else
          _productGrid(products, wide, pos),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 0 : 14),
      child: wide
          ? content
          : SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: content,
            ),
    );
  }

  Widget _productGrid(List<Product> products, bool wide, PosState pos) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = wide
              ? (constraints.maxWidth / 205).floor().clamp(2, 4)
              : (constraints.maxWidth / 165).floor().clamp(2, 3);
          return GridView.builder(
            shrinkWrap: !wide,
            physics: wide ? null : const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: wide ? .91 : .68,
            ),
            itemCount: products.length,
            itemBuilder: (context, index) => MotionEntrance(
              key: ValueKey(products[index].id),
              delay: Duration(milliseconds: (index * 24).clamp(0, 180)),
              child: _ProductCard(
                product: products[index],
                compact: !wide,
                quantity: pos.cart
                    .where((line) => line.product.id == products[index].id)
                    .fold(0, (total, line) => total + line.quantity),
                onTap: products[index].available
                    ? () => _addOrWarn(products[index])
                    : null,
                onDecrease: products[index].available
                    ? () => _decreaseProduct(products[index])
                    : null,
                onIncrease: products[index].available
                    ? () => _increaseOrWarn(products[index])
                    : null,
              ),
            ),
          );
        },
      );

  /// A menu whose ingredients cannot cover one serving never enters the cart.
  /// Tapping it tells the cashier which ingredients to restock.
  void _warnStockShortage(Product product) {
    final names = product.stockShortages.map((s) => s.name).join(', ');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(
            '${product.name} tidak bisa dibuat: bahan kurang ($names). Beli bahan dulu.'),
      ));
  }

  void _addOrWarn(Product product) {
    if (product.hasStockShortage) {
      _warnStockShortage(product);
      return;
    }
    _addProduct(product);
  }

  void _increaseOrWarn(Product product) {
    if (product.hasStockShortage) {
      _warnStockShortage(product);
      return;
    }
    _increaseProduct(product);
  }

  void _addProduct(Product product) {
    if (product.modifierGroups.isEmpty && product.sizeVariants.isEmpty) {
      ref.read(posControllerProvider.notifier).addToCart(product, const []);
    } else {
      _showModifiers(context, product);
    }
  }

  void _increaseProduct(Product product) {
    final matchingLines = ref
        .read(posControllerProvider)
        .value
        ?.cart
        .where((line) => line.product.id == product.id)
        .toList(growable: false);
    if (product.modifierGroups.isEmpty && product.sizeVariants.isEmpty) {
      ref.read(posControllerProvider.notifier).addToCart(product, const []);
    } else if (matchingLines?.length == 1) {
      final line = matchingLines!.single;
      ref.read(posControllerProvider.notifier).addToCart(
            product,
            line.options,
            sizeVariant: line.sizeVariant,
          );
    } else {
      _showModifiers(context, product);
    }
  }

  void _decreaseProduct(Product product) {
    final cart =
        ref.read(posControllerProvider).value?.cart ?? const <CartLine>[];
    final matchingLine = cart.lastWhere(
      (line) => line.product.id == product.id,
      orElse: () => CartLine(
        id: '',
        product: product,
        options: const [],
        quantity: 0,
      ),
    );
    if (matchingLine.id.isNotEmpty) {
      ref
          .read(posControllerProvider.notifier)
          .changeQuantity(matchingLine.id, -1);
    }
  }

  Widget _searchBox() => SizedBox(
        height: 44,
        child: TextField(
          onChanged: (value) => setState(() => _query = value.trim()),
          decoration: InputDecoration(
            hintText: 'Cari kopi favorit…',
            prefixIcon: const Icon(Icons.search_rounded, size: 19),
            suffixIcon: _query.isEmpty
                ? const Icon(Icons.tune_rounded, size: 17)
                : IconButton(
                    onPressed: () => setState(() => _query = ''),
                    icon: const Icon(Icons.close, size: 17),
                    tooltip: 'Hapus pencarian',
                  ),
            contentPadding: EdgeInsets.zero,
          ),
        ),
      );

  Widget _emptyCatalog() => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.menu_book_outlined,
                color: AppPalette.inkFaint, size: 34),
            SizedBox(height: 9),
            Text('Katalog belum tersedia',
                style: TextStyle(fontWeight: FontWeight.w700)),
            SizedBox(height: 4),
            Text('Minta Owner menambahkan menu ke katalog.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 12)),
          ],
        ),
      );

  Widget _emptySearch() => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.search_off_rounded,
                color: AppPalette.inkFaint, size: 34),
            const SizedBox(height: 9),
            const Text('Belum ketemu menunya',
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Coba kata lain atau pilih kategori berbeda.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 12)),
          ],
        ),
      );

  Widget _mobileCartBar(PosState pos, PosBillBreakdown bill) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
          child: Material(
            color: AppPalette.roast,
            borderRadius: BorderRadius.zero,
            child: MotionPressable(
              borderRadius: BorderRadius.zero,
              onTap: widget.onCheckout,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .15),
                          shape: BoxShape.circle),
                      child: AnimatedSwitcher(
                        duration: MotionDuration.resolve(
                            context, MotionDuration.state),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                          scale: animation,
                          child:
                              FadeTransition(opacity: animation, child: child),
                        ),
                        child: Text(
                          '${pos.itemCount}',
                          key: ValueKey(pos.itemCount),
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Expanded(
                        child: Text('Lihat pesanan',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13))),
                    AnimatedSwitcher(
                      duration:
                          MotionDuration.resolve(context, MotionDuration.state),
                      reverseDuration:
                          MotionDuration.resolve(context, MotionDuration.press),
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, .18),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: Text(
                        formatRupiah(bill.total),
                        key: ValueKey(bill.total),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 14),
                      ),
                    ),
                    const SizedBox(width: 7),
                    const Icon(Icons.arrow_forward_rounded,
                        color: Colors.white, size: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _buildCart(
    PosState pos,
    PosBillBreakdown bill,
    AsyncValue<DiscountQuote?> quoteState,
  ) {
    if (pos.cart.isEmpty) {
      return AnimatedSwitcher(
        duration: MotionDuration.resolve(context, MotionDuration.enter),
        child: Container(
          key: const ValueKey('cart-empty'),
          decoration: BoxDecoration(
              color: AppPalette.surface,
              border: Border.all(color: AppPalette.line),
              borderRadius: BorderRadius.zero),
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Expanded(
                    child: Text('Pesanan baru',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700))),
                _countTag('0 item')
              ]),
              const SizedBox(height: 16),
              Expanded(
                  child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                        color: AppPalette.surfaceSoft, shape: BoxShape.circle),
                    child: const Icon(Icons.local_cafe_outlined,
                        color: AppPalette.roast, size: 28)),
                const SizedBox(height: 13),
                const Text('Keranjang masih kosong',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                const Text('Pilih minuman untuk mulai meracik.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppPalette.inkFaint, fontSize: 12))
              ]))),
              if (!pos.usesServerCatalog) _demoNote(),
            ],
          ),
        ),
      );
    }
    return AnimatedSwitcher(
      duration: MotionDuration.resolve(context, MotionDuration.enter),
      child: Container(
        key: const ValueKey('cart-filled'),
        decoration: BoxDecoration(
            color: AppPalette.surface,
            border: Border.all(color: AppPalette.line),
            borderRadius: BorderRadius.zero),
        padding: const EdgeInsets.fromLTRB(18, 17, 18, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Expanded(
                  child: Text('Pesanan baru',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w700))),
              _countTag('${pos.itemCount} item')
            ]),
            const SizedBox(height: 5),
            const Text('Periksa racikan sebelum dicatat.',
                style: TextStyle(color: AppPalette.inkFaint, fontSize: 11)),
            const Divider(height: 24),
            Expanded(
              child: AnimatedSwitcher(
                duration: MotionDuration.resolve(context, MotionDuration.state),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, .025),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: ListView.separated(
                  key: ValueKey(pos.cart.map((line) => line.id).join('|')),
                  itemCount: pos.cart.length,
                  separatorBuilder: (_, __) => const Divider(height: 20),
                  itemBuilder: (context, index) => _CartLineTile(
                    key: ValueKey(pos.cart[index].id),
                    line: pos.cart[index],
                    onChange: (change) => ref
                        .read(posControllerProvider.notifier)
                        .changeQuantity(pos.cart[index].id, change),
                    onRemove: () => ref
                        .read(posControllerProvider.notifier)
                        .removeLine(pos.cart[index].id),
                  ),
                ),
              ),
            ),
            if (!pos.usesServerCatalog) _demoNote(),
            const SizedBox(height: 10),
            _TotalRow(label: 'Subtotal', value: formatRupiah(bill.subtotal)),
            const SizedBox(height: 6),
            _TotalRow(label: 'Diskon', value: formatRupiah(-bill.discount)),
            if (pos.usesServerCatalog && quoteState.isLoading)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: LinearProgressIndicator(
                    key: ValueKey('cashier-discount-loading'), minHeight: 2),
              )
            else if (pos.usesServerCatalog && quoteState.hasError)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Diskon otomatis tidak tersedia. Coba lagi sebelum menagih.',
                  key: ValueKey('cashier-discount-error'),
                  style: TextStyle(fontSize: 10, color: AppPalette.danger),
                ),
              )
            else if (pos.usesServerCatalog &&
                (quoteState.value?.presets.isNotEmpty ?? false))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  quoteState.value!.presets
                      .map((preset) =>
                          '${preset['name']} · potongan ${formatRupiah((preset['amount'] as num?)?.toInt() ?? 0)}')
                      .join('\n'),
                  key: const ValueKey('cashier-discount-applied'),
                  style:
                      const TextStyle(fontSize: 10, color: AppPalette.success),
                ),
              ),
            const SizedBox(height: 6),
            _TotalRow(
                label: 'Pajak (${PosBillBreakdown.taxPercent}%)',
                value: formatRupiah(bill.tax)),
            const Divider(height: 23),
            AnimatedSwitcher(
              duration: MotionDuration.resolve(context, MotionDuration.state),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, .12),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _TotalRow(
                key: ValueKey(bill.total),
                label: 'Total tagihan',
                value: formatRupiah(bill.total),
                large: true,
              ),
            ),
            const SizedBox(height: 12),
            const Text('METODE PEMBAYARAN',
                style: TextStyle(
                    color: AppPalette.inkFaint,
                    fontSize: 9,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: _CartPaymentOption(
                    label: 'Cash',
                    icon: Icons.payments_outlined,
                    selected: _paymentMethod == PaymentMethod.cash,
                    onTap: () => setState(() {
                      _paymentMethod = PaymentMethod.cash;
                      _checkoutError = null;
                    }),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: _CartPaymentOption(
                    label: 'QRIS',
                    icon: Icons.qr_code_2_rounded,
                    selected: _paymentMethod == PaymentMethod.qris,
                    onTap: () => setState(() {
                      _paymentMethod = PaymentMethod.qris;
                      _checkoutError = null;
                    }),
                  ),
                ),
              ],
            ),
            if (_paymentMethod == PaymentMethod.qris) ...[
              const SizedBox(height: 7),
              const Text(
                'QRIS dicatat manual; verifikasi pembayaran di aplikasi merchant.',
                key: ValueKey('qris-manual-payment-note'),
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 10,
                  height: 1.3,
                ),
              ),
            ],
            if (_paymentMethod == PaymentMethod.cash) ...[
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('cash-received-field'),
                controller: _cashReceivedController,
                keyboardType: TextInputType.number,
                inputFormatters: [RupiahInputFormatter()],
                onChanged: (_) => setState(() => _checkoutError = null),
                decoration: InputDecoration(
                  prefixText: 'Rp ',
                  labelText: 'Uang diterima',
                  isDense: true,
                  suffixIcon: TextButton(
                    onPressed: () => _setCashReceived(bill.total),
                    child: const Text('Uang pas'),
                  ),
                ),
              ),
            ],
            if (_checkoutError != null) ...[
              const SizedBox(height: 6),
              Text(_checkoutError!,
                  key: const ValueKey('inline-checkout-error'),
                  style: const TextStyle(
                      color: AppPalette.danger,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _completingOrder || pos.cart.isEmpty
                    ? null
                    : () => _completeOrder(bill.total),
                icon: _completingOrder
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.check_rounded, size: 17),
                label: Text(
                  _paymentMethod == PaymentMethod.qris
                      ? 'Catat QRIS'
                      : 'Complete Order',
                ),
                style: FilledButton.styleFrom(
                    backgroundColor: AppPalette.turquoise,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.zero)),
              ),
            ),
            const SizedBox(height: 4),
          ],
        ),
      ),
    );
  }

  Widget _countTag(String text) => AnimatedSwitcher(
        duration: MotionDuration.resolve(context, MotionDuration.state),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: animation, child: child),
        ),
        child: Container(
          key: ValueKey(text),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
              color: AppPalette.surfaceSoft, borderRadius: BorderRadius.zero),
          child: Text(text,
              style: const TextStyle(
                  color: AppPalette.inkSoft,
                  fontSize: 10,
                  fontWeight: FontWeight.w700)),
        ),
      );

  Widget _demoNote() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
            color: AppPalette.warningBg, borderRadius: BorderRadius.zero),
        child: const Row(children: [
          Icon(Icons.science_outlined, size: 14, color: AppPalette.warning),
          SizedBox(width: 7),
          Expanded(
              child: Text('Data menu contoh · belum tersambung ke katalog',
                  style: TextStyle(
                      color: AppPalette.warning,
                      fontSize: 10,
                      fontWeight: FontWeight.w600)))
        ]),
      );

  Future<void> _showModifiers(BuildContext context, Product product) async {
    final selected = <String, List<ModifierOption>>{};
    for (final group in product.modifierGroups) {
      if (group.required && group.options.isNotEmpty) {
        selected[group.id] = [group.options.first];
      }
    }
    MenuSizeVariant? selectedSize = product.sizeVariants.length == 1
        ? product.sizeVariants.single
        : product.sizeVariants
            .where((size) => size.name == 'Reguler')
            .firstOrNull;
    final quantity = ValueNotifier<int>(1);
    var selectedQuantity = 1;
    final addedSelection = await showModalBottomSheet<_CashierSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) =>
          StatefulBuilder(builder: (context, setSheetState) {
        final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
        final allSelected = selected.values.expand((items) => items).toList();
        final price = product.price +
            (selectedSize?.priceAdjustment ?? 0) +
            allSelected.fold<int>(0, (sum, item) => sum + item.priceAdjustment);
        final canAdd = (product.sizeVariants.isEmpty || selectedSize != null) &&
            product.modifierGroups.every((group) =>
                (selected[group.id] ?? []).length >= group.minimumSelections);
        return Padding(
          padding: EdgeInsets.fromLTRB(10, 12, 10, 12 + bottomInset),
          child: Container(
            constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .86),
            decoration: BoxDecoration(
                color: AppPalette.surface,
                border: Border.all(color: AppPalette.line),
                borderRadius: BorderRadius.zero,
                boxShadow: [
                  BoxShadow(
                    color: AppPalette.ink.withValues(alpha: .12),
                    blurRadius: 24,
                    offset: const Offset(0, -8),
                  ),
                ]),
            child: Column(
              children: [
                Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 10, bottom: 16),
                    decoration: BoxDecoration(
                        color: AppPalette.lineStrong,
                        borderRadius: BorderRadius.zero)),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(product.category.toUpperCase(),
                                      style: const TextStyle(
                                          color: AppPalette.inkFaint,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1)),
                                  const SizedBox(height: 5),
                                  Text(product.name,
                                      style: const TextStyle(
                                          fontSize: 21,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -.5)),
                                  const SizedBox(height: 4),
                                  Text(product.description,
                                      style: const TextStyle(
                                          color: AppPalette.inkFaint,
                                          fontSize: 12))
                                ])),
                            IconButton(
                                onPressed: () => Navigator.pop(sheetContext),
                                icon: const Icon(Icons.close),
                                tooltip: 'Tutup')
                          ]),
                      const SizedBox(height: 16),
                      MenuArtwork(product: product),
                      const SizedBox(height: 15),
                      if (product.sizeVariants.isNotEmpty) ...[
                        const Text('Pilih ukuran',
                            style: TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        Material(
                          type: MaterialType.transparency,
                          child: RadioGroup<String>(
                            groupValue: selectedSize?.id,
                            onChanged: (id) => setSheetState(() {
                              selectedSize = product.sizeVariants
                                  .where((candidate) => candidate.id == id)
                                  .firstOrNull;
                            }),
                            child: Column(children: [
                              for (final size in product.sizeVariants)
                                RadioListTile<String>(
                                  key: ValueKey('cashier-size-${size.id}'),
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(size.name),
                                  subtitle: Text(size.priceAdjustment > 0
                                      ? '+${formatRupiah(size.priceAdjustment)}'
                                      : 'Harga dasar'),
                                  value: size.id,
                                ),
                            ]),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      for (final group in product.modifierGroups) ...[
                        Row(children: [
                          Expanded(
                              child: Text(group.title,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      letterSpacing: -.2))),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: group.required
                                  ? AppPalette.crema
                                  : AppPalette.surfaceSoft,
                              borderRadius: BorderRadius.zero,
                              border: Border.all(
                                  color: group.required
                                      ? const Color(0xffd4e2d8)
                                      : AppPalette.line),
                            ),
                            child: Text(
                              group.minimumSelections > 0
                                  ? 'PILIH ${group.minimumSelections}–${group.maxSelections}'
                                  : group.maxSelections > 1
                                      ? 'OPSIONAL · MAKS ${group.maxSelections}'
                                      : 'BOLEH DILEWATI',
                              style: TextStyle(
                                  color: group.required
                                      ? AppPalette.roast
                                      : AppPalette.inkFaint,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: .45,
                                  fontSize: 8),
                            ),
                          )
                        ]),
                        const SizedBox(height: 9),
                        for (final option in group.options)
                          _ModifierOptionTile(
                            option: option,
                            selected: (selected[group.id] ?? [])
                                .any((item) => item.id == option.id),
                            multiple: group.maxSelections > 1,
                            onTap: () => setSheetState(() {
                              final current = <ModifierOption>[
                                ...(selected[group.id] ?? <ModifierOption>[])
                              ];
                              if (current.any((item) => item.id == option.id)) {
                                current.removeWhere(
                                    (item) => item.id == option.id);
                              } else if (group.maxSelections > 1) {
                                if (current.length < group.maxSelections) {
                                  current.add(option);
                                }
                              } else {
                                current
                                  ..clear()
                                  ..add(option);
                              }
                              selected[group.id] = current;
                            }),
                          ),
                        const SizedBox(height: 13),
                      ],
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 13),
                    child: Row(children: [
                      Container(
                          decoration: BoxDecoration(
                              color: AppPalette.surfaceSoft,
                              borderRadius: BorderRadius.zero),
                          child: Row(children: [
                            IconButton(
                                onPressed: quantity.value > 1
                                    ? () => setSheetState(() {
                                          quantity.value = quantity.value - 1;
                                          selectedQuantity = quantity.value;
                                        })
                                    : null,
                                icon: const Icon(Icons.remove, size: 17),
                                tooltip: 'Kurangi jumlah'),
                            ValueListenableBuilder<int>(
                              valueListenable: quantity,
                              builder: (context, value, _) => AnimatedSwitcher(
                                duration: MotionDuration.resolve(
                                    context, MotionDuration.press),
                                transitionBuilder: (child, animation) =>
                                    FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                      scale: animation, child: child),
                                ),
                                child: Text(
                                  '$value',
                                  key: ValueKey(value),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                              ),
                            ),
                            IconButton(
                                onPressed: () => setSheetState(() {
                                      quantity.value = quantity.value + 1;
                                      selectedQuantity = quantity.value;
                                    }),
                                icon: const Icon(Icons.add, size: 17),
                                tooltip: 'Tambah jumlah')
                          ])),
                      const SizedBox(width: 10),
                      Expanded(
                          child: SizedBox(
                              height: 48,
                              child: FilledButton(
                                  onPressed: canAdd
                                      ? () => Navigator.pop(
                                            sheetContext,
                                            _CashierSelection(
                                              options: allSelected,
                                              sizeVariant: selectedSize,
                                            ),
                                          )
                                      : null,
                                  style: FilledButton.styleFrom(
                                      backgroundColor: AppPalette.roast,
                                      foregroundColor: Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.zero)),
                                  child: AnimatedSwitcher(
                                    duration: MotionDuration.resolve(
                                        context, MotionDuration.state),
                                    transitionBuilder: (child, animation) =>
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
                                      'Tambah · ${formatRupiah(price * selectedQuantity)}',
                                      key: ValueKey(
                                          '${price}_$selectedQuantity'),
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12),
                                    ),
                                  ))))
                    ]),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
    quantity.dispose();
    if (addedSelection != null && context.mounted) {
      for (var i = 0; i < selectedQuantity; i++) {
        ref.read(posControllerProvider.notifier).addToCart(
              product,
              addedSelection.options,
              sizeVariant: addedSelection.sizeVariant,
            );
      }
    }
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.onTap,
    required this.compact,
    required this.quantity,
    required this.onDecrease,
    required this.onIncrease,
  });

  final Product product;
  final VoidCallback? onTap;
  final bool compact;
  final int quantity;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) => MotionPressable(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        scale: .975,
        child: Container(
          padding: EdgeInsets.all(compact ? 8 : 10),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.zero,
              border: Border.all(color: AppPalette.line)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: MenuArtwork(product: product, compact: compact)),
            SizedBox(height: compact ? 7 : 10),
            Tooltip(
              message: product.name,
              child: Text(product.name,
                  maxLines: 2,
                  style: TextStyle(
                      fontSize: compact ? 12 : 13,
                      height: 1.2,
                      fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 3),
            if (!compact)
              Text(product.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      const TextStyle(color: AppPalette.inkFaint, fontSize: 9)),
            if (product.hasStockShortage)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  'Bahan kurang: ${product.stockShortages.map((s) => s.name).join(', ')}. Beli bahan dulu.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppPalette.danger, fontSize: 9, height: 1.2),
                ),
              ),
            SizedBox(height: compact ? 5 : 9),
            Row(children: [
              Expanded(
                  child: Text(formatRupiah(product.price),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: compact ? 12 : 13,
                          fontWeight: FontWeight.w800,
                          color: AppPalette.ink))),
              if (quantity > 0)
                _ProductQuantityControl(
                  productId: product.id,
                  quantity: quantity,
                  enabled: product.available,
                  onDecrease: onDecrease,
                  onIncrease: onIncrease,
                )
              else
                IconButton(
                  key: ValueKey('product-card-add-${product.id}'),
                  onPressed: onIncrease,
                  tooltip: product.hasStockShortage
                      ? 'Bahan kurang, beli dulu'
                      : 'Tambah ${product.name}',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints.tightFor(width: 30, height: 30),
                  style: IconButton.styleFrom(
                    backgroundColor:
                        product.available && !product.hasStockShortage
                            ? AppPalette.roast
                            : AppPalette.line,
                    foregroundColor: Colors.white,
                    shape: const RoundedRectangleBorder(),
                  ),
                  icon: const Icon(Icons.add, size: 18),
                ),
            ]),
          ]),
        ),
      );
}

class _ProductQuantityControl extends StatelessWidget {
  const _ProductQuantityControl({
    required this.productId,
    required this.quantity,
    required this.enabled,
    required this.onDecrease,
    required this.onIncrease,
  });

  final String productId;
  final int quantity;
  final bool enabled;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey('product-card-quantity-$productId'),
        height: 30,
        decoration: BoxDecoration(
          color: AppPalette.crema,
          border: Border.all(color: const Color(0xffd4e2d8)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 26,
            height: 28,
            child: IconButton(
              onPressed: enabled ? onDecrease : null,
              tooltip: 'Kurangi jumlah',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.remove, size: 14),
              color: AppPalette.roast,
            ),
          ),
          SizedBox(
            key: ValueKey('product-card-count-$productId'),
            width: 18,
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppPalette.roastDeep,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          SizedBox(
            width: 26,
            height: 28,
            child: IconButton(
              onPressed: enabled ? onIncrease : null,
              tooltip: 'Tambah jumlah',
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.add, size: 14),
              color: AppPalette.roast,
            ),
          ),
        ]),
      );
}

class _CartPaymentOption extends StatelessWidget {
  const _CartPaymentOption({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 15),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        style: OutlinedButton.styleFrom(
          foregroundColor: selected ? Colors.white : AppPalette.inkSoft,
          backgroundColor: selected ? AppPalette.turquoise : AppPalette.surface,
          side: BorderSide(
              color: selected ? AppPalette.turquoise : AppPalette.line),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
        ),
      );
}

class _CartLineTile extends StatelessWidget {
  const _CartLineTile(
      {super.key,
      required this.line,
      required this.onChange,
      required this.onRemove});
  final CartLine line;
  final ValueChanged<int> onChange;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
                child: Text(line.product.name,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 12))),
            AnimatedSwitcher(
              duration: MotionDuration.resolve(context, MotionDuration.state),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: Text(
                formatRupiah(line.lineTotal),
                key: ValueKey(line.lineTotal),
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
              ),
            ),
            const SizedBox(width: 3),
            IconButton(
                onPressed: onRemove,
                icon: const Icon(Icons.close, size: 15),
                tooltip: 'Hapus ${line.product.name}',
                visualDensity: VisualDensity.compact)
          ]),
          if (line.options.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                    line.options.map((option) => option.name).join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppPalette.inkFaint, fontSize: 9, height: 1.4))),
          const SizedBox(height: 7),
          Row(children: [
            Text(formatRupiah(line.unitPrice),
                style:
                    const TextStyle(color: AppPalette.inkFaint, fontSize: 10)),
            const Spacer(),
            _QuantityStepper(quantity: line.quantity, onChange: onChange)
          ]),
        ],
      );
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({required this.quantity, required this.onChange});
  final int quantity;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Container(
        height: 29,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: BoxDecoration(
            color: AppPalette.surfaceSoft,
            borderRadius: BorderRadius.zero,
            border: Border.all(color: AppPalette.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
              onPressed: () => onChange(-1),
              icon: const Icon(Icons.remove, size: 13),
              tooltip: 'Kurangi jumlah',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 27)),
          SizedBox(
            width: 19,
            child: AnimatedSwitcher(
              duration: MotionDuration.resolve(context, MotionDuration.press),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(scale: animation, child: child),
              ),
              child: Text(
                '$quantity',
                key: ValueKey(quantity),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          IconButton(
              onPressed: () => onChange(1),
              icon: const Icon(Icons.add, size: 13),
              tooltip: 'Tambah jumlah',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 27))
        ]),
      );
}

class _ModifierOptionTile extends StatelessWidget {
  const _ModifierOptionTile(
      {required this.option,
      required this.selected,
      required this.multiple,
      required this.onTap});
  final ModifierOption option;
  final bool selected;
  final bool multiple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: option.name,
        value: selected ? 'Dipilih' : null,
        child: MotionPressable(
          onTap: onTap,
          borderRadius: BorderRadius.zero,
          child: AnimatedContainer(
            duration: MotionDuration.resolve(context, MotionDuration.state),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.only(bottom: 7),
            decoration: BoxDecoration(
              color: selected ? AppPalette.crema : AppPalette.surface,
              border: Border.all(
                color: selected ? const Color(0xff9db8a5) : AppPalette.line,
                width: selected ? 1.3 : 1,
              ),
              borderRadius: BorderRadius.zero,
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: AppPalette.roast.withValues(alpha: .07),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
              child: Row(children: [
                AnimatedContainer(
                  duration:
                      MotionDuration.resolve(context, MotionDuration.state),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: selected ? AppPalette.roast : Colors.transparent,
                    shape: multiple ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius: multiple ? BorderRadius.zero : null,
                    border: Border.all(
                      color:
                          selected ? AppPalette.roast : AppPalette.lineStrong,
                      width: selected ? 1.5 : 1.4,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          multiple ? Icons.check_rounded : Icons.circle,
                          color: Colors.white,
                          size: multiple ? 16 : 9,
                        )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(option.name,
                      style: TextStyle(
                          color:
                              selected ? AppPalette.roastDeep : AppPalette.ink,
                          fontSize: 12,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600)),
                ),
                if (option.priceAdjustment > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withValues(alpha: .75)
                          : AppPalette.surfaceSoft,
                      borderRadius: BorderRadius.zero,
                    ),
                    child: Text('+${formatRupiah(option.priceAdjustment)}',
                        style: const TextStyle(
                            color: AppPalette.inkSoft,
                            fontSize: 10,
                            fontWeight: FontWeight.w700)),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(
      {super.key,
      required this.label,
      required this.value,
      this.large = false});

  final String label;
  final String value;
  final bool large;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: large ? 12 : 10,
                    color: large ? AppPalette.ink : AppPalette.inkFaint,
                    fontWeight: large ? FontWeight.w700 : FontWeight.w500))),
        Text(value,
            style: TextStyle(
                fontSize: large ? 17 : 12,
                fontWeight: FontWeight.w800,
                color: AppPalette.ink))
      ]);
}
