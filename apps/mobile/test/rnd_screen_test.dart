import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';
import 'package:hallo_kafein_pos/features/pos/rnd_screen.dart';

void main() {
  testWidgets('menampilkan draf dengan status, HPP, dan harga saran',
      (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Papan eksperimen'), findsOneWidget);
    expect(find.text('Es kopi kelapa'), findsOneWidget);
    expect(find.text('Ide'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('7/9'), findsOneWidget);
    expect(find.text('Rp7.500'), findsOneWidget);
    expect(find.text('Rp18.750'), findsOneWidget);
    expect(find.text('Biji arabika'), findsOneWidget);
    expect(find.text('2 uji · rata-rata 6,5/9'), findsOneWidget);
    expect(find.textContaining('Rina'), findsOneWidget);
    expect(find.textContaining('→ Giling lebih halus'), findsOneWidget);
    expect(find.textContaining('Biaya bahan uji Rp8.500'), findsOneWidget);
    expect(
      find.textContaining('Stok tidak terpotong: Biji arabika: Stok tidak cukup'),
      findsOneWidget,
    );
    expect(find.textContaining('1 uji tanpa potong stok'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('rnd-attach-photo-trial-2')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('rnd-submit-draft-1')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('rnd-approve-draft-1')),
      findsOneWidget,
    );

    client.close();
    container.dispose();
  });

  testWidgets('menyimpan draf baru dengan bahan dan takaran', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rnd-add-draft')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('rnd-name')),
      'Latte kelapa',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-line-item-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-line-item-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biji arabika').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rnd-line-qty-0')),
      '18',
    );
    await tester.tap(find.byKey(const ValueKey('rnd-save')));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere(
      (request) =>
          request.method == 'POST' &&
          request.path.endsWith('/development'),
    );
    final body = request.data as Map<String, dynamic>;
    expect(body['name'], 'Latte kelapa');
    expect(body['targetMarginPercent'], 60);
    expect(body['cupSize'], 'REGULAR');
    expect(body['lines'], [
      {'inventoryItemId': 'item-bean', 'quantity': 18.0},
    ]);
    expect(adapter.requests.any((request) => request.path.endsWith('/development')), isTrue);
    expect(find.text('Belum ada eksperimen'), findsNothing);

    client.close();
    container.dispose();
  });

  testWidgets('gelas terisi mengikuti ukuran dan takaran bahan', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('rnd-add-draft')));
    await tester.pumpAndSettle();

    expect(find.text('0 / 240 ml · 0%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rnd-cup-large')));
    await tester.pumpAndSettle();
    expect(find.text('0 / 400 ml · 0%'), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-line-item-0')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-line-item-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Biji arabika').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rnd-line-qty-0')),
      '100',
    );
    await tester.pumpAndSettle();

    expect(find.text('100 / 400 ml · 25%'), findsOneWidget);

    client.close();
    container.dispose();
  });

  testWidgets('form ubah memakai ukuran gelas yang tersimpan', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-edit-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-edit-draft-1')));
    await tester.pumpAndSettle();

    expect(find.text('18 / 400 ml · 5%'), findsOneWidget);

    client.close();
    container.dispose();
  });

  testWidgets('draf lama tanpa cupSize terbaca sebagai Reguler', (tester) async {
    final adapter = _RndAdapter()..drafts.first.remove('cupSize');
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-edit-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-edit-draft-1')));
    await tester.pumpAndSettle();

    expect(find.text('18 / 240 ml · 8%'), findsOneWidget);

    client.close();
    container.dispose();
  });

  testWidgets('mengulang uji menyalin takaran sebelumnya', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-repeat-trial-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-repeat-trial-1')));
    await tester.pumpAndSettle();

    expect(find.text('Ulangi uji coba'), findsOneWidget);
    expect(find.text('18'), findsWidgets);
    expect(find.text('300'), findsWidgets);

    client.close();
    container.dispose();
  });

  testWidgets('membandingkan dua uji coba', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-compare-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-compare-draft-1')));
    await tester.pumpAndSettle();

    expect(find.text('Bandingkan uji'), findsOneWidget);
    expect(find.text('Dosis'), findsOneWidget);
    expect(find.text('Aftertaste'), findsOneWidget);

    client.close();
    container.dispose();
  });

  testWidgets('mencatat uji coba dengan skor rasa', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-trial-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-trial-draft-1')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rnd-trial-dose')),
      '18',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rnd-trial-water')),
      '300',
    );
    await tester.tap(find.byKey(const ValueKey('rnd-trial-score-8')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('rnd-trial-taster')),
      'Rina',
    );
    await tester.enterText(
      find.byKey(const ValueKey('rnd-trial-next')),
      'Kurangi air',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('rnd-trial-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-trial-save')));
    await tester.pumpAndSettle();

    final request = adapter.requests.lastWhere(
      (request) =>
          request.method == 'POST' && request.path.endsWith('/trials'),
    );
    final body = request.data as Map<String, dynamic>;
    expect(body['score'], 8);
    expect(body['doseGram'], 18.0);
    expect(body['waterMl'], 300.0);
    expect(body['taster'], 'Rina');
    expect(body['nextStep'], 'Kurangi air');
    expect(find.text('Uji coba tersimpan.'), findsOneWidget);

    client.close();
    container.dispose();
  });

  testWidgets('menolak simpan uji tanpa skor rasa', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-trial-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-trial-draft-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-trial-save')));
    await tester.pumpAndSettle();

    expect(find.text('Pilih skor rasa 1 sampai 9.'), findsOneWidget);
    expect(
      adapter.requests.any((request) => request.path.endsWith('/trials')),
      isFalse,
    );

    client.close();
    container.dispose();
  });

  testWidgets('menyetujui draf setelah konfirmasi', (tester) async {
    final adapter = _RndAdapter();
    final (client, container) = _pump(adapter);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: RndScreen()),
    ));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('rnd-approve-draft-1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-approve-draft-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rnd-approve-confirm')));
    await tester.pumpAndSettle();

    expect(
      adapter.requests.any(
        (request) =>
            request.method == 'POST' &&
            request.path.endsWith('/development/draft-1/approve'),
      ),
      isTrue,
    );
    expect(
      find.text('Menu tersimpan dengan harga Rp18.750.'),
      findsOneWidget,
    );

    client.close();
    container.dispose();
  });
}

(PosApiClient, ProviderContainer) _pump(_RndAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
    ..httpClientAdapter = adapter;
  final client = PosApiClient(baseUrl: 'https://pos.example.test', dio: dio);
  client.setSessionToken('test-token');
  final container = ProviderContainer(
    overrides: [posApiClientProvider.overrideWithValue(client)],
  );
  return (client, container);
}

class _RndAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  final List<Map<String, dynamic>> drafts = [
    {
      'id': 'draft-1',
      'name': 'Es kopi kelapa',
      'category': 'Kopi',
      'description': '',
      'cupSize': 'LARGE',
      'targetMarginPercent': 60,
      'status': 'DRAFT',
      'notes': null,
      'decisionNote': null,
      'menuItemId': null,
      'menuName': null,
      'menuPrice': null,
      'approvedAt': null,
      'hpp': 7500,
      'suggestedPrice': 18750,
      'trialCount': 2,
      'averageScore': 6.5,
      'latestTrial': {
        'doseGram': 18,
        'waterMl': 300,
        'ratio': 16.667,
        'brewTempC': 93,
        'brewSeconds': 150,
        'score': 7,
      },
      'trials': [
        {
          'id': 'trial-1',
          'doseGram': 18,
          'waterMl': 300,
          'ratio': 16.667,
          'brewTempC': 93,
          'brewSeconds': 150,
          'score': 7,
          'aroma': 7,
          'taster': 'Rina',
          'nextStep': 'Giling lebih halus',
          'costIdr': 4500,
        },
        {
          'id': 'trial-2',
          'doseGram': 16,
          'waterMl': 300,
          'ratio': 18.75,
          'brewTempC': 93,
          'brewSeconds': 140,
          'score': 6,
          'taster': 'Budi',
          'costIdr': 4000,
          'stockIssue': 'Biji arabika: Stok tidak cukup',
        },
      ],
      'lines': [
        {
          'id': 'line-1',
          'inventoryItemId': 'item-bean',
          'ingredientName': 'Biji arabika',
          'baseUnit': 'GRAM',
          'quantity': 18,
          'unitCost': 250,
        },
      ],
    },
  ];

  final List<Map<String, dynamic>> items = [
    {
      'id': 'item-bean',
      'code': 'BEAN',
      'name': 'Biji arabika',
      'baseUnit': 'GRAM',
      'onHand': '1000',
      'reorderLevel': '0',
      'averageUnitCost': '250',
      'isActive': true,
    },
    {
      'id': 'item-coconut',
      'code': 'COCONUT',
      'name': 'Kelapa parut',
      'baseUnit': 'GRAM',
      'onHand': '500',
      'reorderLevel': '0',
      'averageUnitCost': '25',
      'isActive': true,
    },
  ];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final path = options.path;
    Object? body;

    if (options.method == 'GET' && path.endsWith('/development')) {
      body = drafts;
    } else if (options.method == 'GET' && path.endsWith('/inventory/items')) {
      body = items;
    } else if (options.method == 'POST' && path.endsWith('/development')) {
      final data = Map<String, dynamic>.from(options.data as Map);
      body = {
        ...drafts.first,
        'id': 'draft-2',
        'name': data['name'],
        'status': 'DRAFT',
      };
    } else if (options.method == 'POST' && path.endsWith('/trials')) {
      body = {
        ...drafts.first,
        'trialCount': 2,
        'averageScore': 7.8,
      };
    } else if (options.method == 'POST' && path.endsWith('/approve')) {
      body = {
        ...drafts.first,
        'status': 'APPROVED',
        'menuItemId': 'menu-1',
        'menuName': 'Es kopi kelapa',
        'menuPrice': 18750,
      };
    } else if (options.method == 'POST' && path.endsWith('/reject')) {
      body = {
        ...drafts.first,
        'status': 'REJECTED',
        'decisionNote': 'Terlalu manis',
      };
    } else if (options.method == 'POST' && path.endsWith('/submit')) {
      body = {...drafts.first, 'status': 'TESTING'};
    } else {
      body = {'ok': true};
    }

    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
