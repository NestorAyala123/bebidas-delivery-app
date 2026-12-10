import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:bebidas_delivery_app/core/di/service_locator.dart';
import 'package:bebidas_delivery_app/core/errors/failures.dart';
import 'package:bebidas_delivery_app/features/delivery/di/delivery_di.dart';
import 'package:bebidas_delivery_app/features/ratings/domain/entities/rating.dart';
import 'package:bebidas_delivery_app/features/ratings/domain/repositories/rating_repository.dart';
import 'package:bebidas_delivery_app/features/ratings/infrastructure/mappers/rating_mapper.dart';
import 'package:bebidas_delivery_app/features/ratings/infrastructure/repositories/mock_rating_repository.dart';
import 'package:bebidas_delivery_app/features/ratings/infrastructure/repositories/supabase_rating_repository.dart';

void main() {
  const validDeliveryUuid = '11111111-1111-4111-8111-111111111111';
  const validCustomerUuid = '22222222-2222-4222-8222-222222222222';
  const validDriverUuid = '33333333-3333-4333-8333-333333333333';
  const validRatingUuid = '44444444-4444-4444-8444-444444444444';

  group('RatingMapper', () {
    test('toInsertMap omite id no-UUID y normaliza comentario vacío', () {
      final rating = Rating(
        id: 'rat-local-1',
        deliveryRequestId: validDeliveryUuid,
        customerId: validCustomerUuid,
        driverId: validDriverUuid,
        score: 5,
        comment: '   ',
        createdAt: DateTime.utc(2026, 12, 10),
      );

      final map = RatingMapper.toInsertMap(rating);
      expect(map.containsKey('id'), isFalse);
      expect(map['delivery_request_id'], validDeliveryUuid);
      expect(map['customer_id'], validCustomerUuid);
      expect(map['driver_id'], validDriverUuid);
      expect(map['score'], 5);
      expect(map['comment'], isNull);
    });

    test('toInsertMap conserva id cuando es UUID válido y fromRow hidrata', () {
      final rating = Rating(
        id: validRatingUuid,
        deliveryRequestId: validDeliveryUuid,
        customerId: validCustomerUuid,
        driverId: validDriverUuid,
        score: 4,
        comment: '  Muy puntual  ',
        createdAt: DateTime.utc(2026, 12, 10, 12),
      );

      final insertMap = RatingMapper.toInsertMap(rating);
      expect(insertMap['id'], validRatingUuid);
      expect(insertMap['comment'], 'Muy puntual');

      final hydrated = RatingMapper.fromRow({
        'id': validRatingUuid,
        'delivery_request_id': validDeliveryUuid,
        'customer_id': validCustomerUuid,
        'driver_id': validDriverUuid,
        'score': 4,
        'comment': 'Muy puntual',
        'created_at': '2026-12-10T12:00:00.000Z',
      });
      expect(hydrated.id, validRatingUuid);
      expect(hydrated.score, 4);
      expect(hydrated.comment, 'Muy puntual');
    });
  });

  group('SupabaseRatingRepository (HTTP simulado)', () {
    late HttpServer server;
    late SupabaseClient client;
    late SupabaseRatingRepository repo;
    late int statusCode;
    late Object? responseBody;
    String? lastMethod;
    String? lastPath;
    Map<String, dynamic>? lastBody;

    setUp(() async {
      statusCode = 200;
      responseBody = const [];
      lastMethod = null;
      lastPath = null;
      lastBody = null;

      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        lastMethod = req.method;
        lastPath = req.uri.path;
        final rawBody = await utf8.decoder.bind(req).join();
        if (rawBody.isNotEmpty) {
          lastBody = jsonDecode(rawBody) as Map<String, dynamic>;
        }
        req.response.statusCode = statusCode;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode(responseBody));
        await req.response.close();
      });

      client = SupabaseClient(
        'http://127.0.0.1:${server.port}',
        'test-anon-key',
      );
      repo = SupabaseRatingRepository(client);
    });

    tearDown(() async {
      await client.dispose();
      await server.close(force: true);
    });

    test('submitRating envía POST y maneja éxito y duplicado 23505', () async {
      statusCode = 201;
      responseBody = {};
      final rating = Rating(
        id: 'rat-local-1',
        deliveryRequestId: validDeliveryUuid,
        customerId: validCustomerUuid,
        driverId: validDriverUuid,
        score: 5,
        comment: 'Excelente',
        createdAt: DateTime.utc(2026, 12, 10),
      );

      final ok = await repo.submitRating(rating);
      expect(ok.isSuccess, isTrue);
      expect(lastMethod, 'POST');
      expect(lastPath, '/rest/v1/ratings');
      expect(lastBody?['score'], 5);
      expect(lastBody?.containsKey('id'), isFalse);

      statusCode = 409;
      responseBody = {
        'code': '23505',
        'message': 'duplicate key value violates unique constraint',
      };
      final dup = await repo.submitRating(rating);
      expect(dup.isFailure, isTrue);
      expect(dup.failureOrNull, isA<BusinessRuleFailure>());
    });

    test('submitRating mapea 42501 RLS a UnauthorizedFailure', () async {
      statusCode = 403;
      responseBody = {
        'code': '42501',
        'message': 'new row violates row-level security policy',
      };
      final rating = Rating(
        id: validRatingUuid,
        deliveryRequestId: validDeliveryUuid,
        customerId: validCustomerUuid,
        driverId: validDriverUuid,
        score: 5,
        createdAt: DateTime.utc(2026, 12, 10),
      );

      final res = await repo.submitRating(rating);
      expect(res.isFailure, isTrue);
      expect(res.failureOrNull, isA<UnauthorizedFailure>());
    });

    test(
      'getRatingsForUser y getRatingByDeliveryRequestId hidratan filas',
      () async {
        responseBody = [
          {
            'id': validRatingUuid,
            'delivery_request_id': validDeliveryUuid,
            'customer_id': validCustomerUuid,
            'driver_id': validDriverUuid,
            'score': 5,
            'comment': 'Rápido',
            'created_at': '2026-12-10T10:00:00.000Z',
          },
        ];

        final listRes = await repo.getRatingsForUser(validDriverUuid);
        expect(listRes.isSuccess, isTrue);
        expect(listRes.dataOrNull, hasLength(1));
        expect(listRes.dataOrNull!.first.score, 5);

        responseBody = {
          'id': validRatingUuid,
          'delivery_request_id': validDeliveryUuid,
          'customer_id': validCustomerUuid,
          'driver_id': validDriverUuid,
          'score': 5,
          'comment': 'Rápido',
          'created_at': '2026-12-10T10:00:00.000Z',
        };
        final oneRes = await repo.getRatingByDeliveryRequestId(
          validDeliveryUuid,
        );
        expect(oneRes.isSuccess, isTrue);
        expect(oneRes.dataOrNull?.id, validRatingUuid);
      },
    );
  });

  group('DeliveryDi fallback', () {
    test(
      'registra MockRatingRepository cuando Supabase no está configurado',
      () {
        sl.reset();
        DeliveryDi().registerDependencies(sl);
        expect(sl.get<RatingRepository>(), isA<MockRatingRepository>());
      },
    );
  });
}
