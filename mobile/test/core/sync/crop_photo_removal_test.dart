import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:isar/isar.dart';
import 'package:mocktail/mocktail.dart';

import 'package:wereda_connect/core/database/schemas/crop_listing.dart';
import 'package:wereda_connect/core/database/schemas/delivery.dart';
import 'package:wereda_connect/core/database/schemas/message.dart';
import 'package:wereda_connect/core/database/schemas/order.dart';
import 'package:wereda_connect/core/database/schemas/sync_operation.dart';
import 'package:wereda_connect/core/database/schemas/trip.dart';
import 'package:wereda_connect/core/network/api_client.dart';
import 'package:wereda_connect/core/network/api_exception.dart';
import 'package:wereda_connect/core/sync/conflict_resolver.dart';
import 'package:wereda_connect/core/sync/isar_marketplace_sync.dart';
import 'package:wereda_connect/core/sync/sync_queue.dart';
import 'package:wereda_connect/features/crop_listing/data/repositories/crop_listing_repository.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_cleanup.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_file_store.dart';

import '../../helpers/crop_photo_fixtures.dart';

class _MockApiClient extends Mock implements ApiClient {}

const _a = 'aaaaaaaa-0000-4000-8000-000000000001';
const _b = 'bbbbbbbb-0000-4000-8000-000000000002';
const _c = 'cccccccc-0000-4000-8000-000000000003';

/// FUP-488: a crop listing row removed from the phone takes its photo files
/// with it, on every path that removes one (a refused create, a 404 or 403
/// on the revert read, a deleted row from a conflict or the crop pull, a
/// marketplace row the pull drops), and never a file another row still
/// points at.
void main() {
  late Isar isar;
  late Directory isarDir;
  late Directory docs;
  late CropPhotoFileStore files;
  late CropPhotoCleanup cleanup;
  late _MockApiClient api;
  late SyncQueue queue;

  setUpAll(() async {
    await Isar.initializeIsarCore(download: true);
  });

  setUp(() async {
    isarDir = Directory.systemTemp.createTempSync('crop_photo_removal_isar_');
    docs = Directory.systemTemp.createTempSync('crop_photo_removal_docs_');
    isar = await Isar.open(
      [
        OrderSchema,
        DeliverySchema,
        SyncOperationSchema,
        MessageSchema,
        CropListingSchema,
        TripSchema,
      ],
      directory: isarDir.path,
      name: 'crop_photo_removal_${DateTime.now().microsecondsSinceEpoch}',
    );
    files = CropPhotoFileStore(documentsDirectory: () async => docs);
    cleanup = CropPhotoCleanup(isar: isar, files: files);
    api = _MockApiClient();
    queue = SyncQueue(isar);
  });

  tearDown(() async {
    await isar.close(deleteFromDisk: true);
    for (final dir in [isarDir, docs]) {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    }
  });

  IsarMarketplaceSync buildSync({String? userId}) => IsarMarketplaceSync(
        api: api,
        isar: isar,
        getCurrentUserId: () async => userId,
        photoCleanup: cleanup,
      );

  CropListing listing(String listingId, {String farmerId = 'me'}) =>
      CropListing()
        ..listingId = listingId
        ..farmerId = farmerId
        ..cropType = 'teff'
        ..quantity = 5
        ..pricePerKg = 40
        ..location = (LatLng()
          ..latitude = 9
          ..longitude = 38)
        ..locationName = 'Adama'
        ..description = ''
        ..status = ListingStatus.active
        ..createdAt = DateTime.utc(2026, 11)
        ..updatedAt = DateTime.utc(2026, 11)
        ..version = 3;

  /// Stores [listingId] with two photos taken on this phone; returns their
  /// file paths.
  Future<List<String>> putWithPhotos(
    String listingId, {
    String farmerId = 'me',
  }) async {
    final photos = <CropPhoto>[];
    for (final draft in testCropPhotos()) {
      photos.add(
        CropPhoto()
          ..photoId = draft.photoId
          ..localPath = await files.save(listingId, draft)
          ..contentType = draft.contentType
          ..sizeBytes = draft.sizeBytes,
      );
    }
    await isar.writeTxn(
      () => isar.cropListings
          .put(listing(listingId, farmerId: farmerId)..photos = photos),
    );
    return [for (final photo in photos) photo.localPath!];
  }

  Directory folderOf(String listingId) =>
      Directory('${docs.path}/crop_photos/$listingId');

  Future<CropListing?> load(String listingId) =>
      isar.cropListings.getByListingId(listingId);

  Map<String, dynamic> serverCrop(String listingId, {String farmerId = 'me'}) =>
      {
        'cropId': listingId,
        'farmerId': farmerId,
        'farmerName': 'Farmer',
        'cropType': 'teff',
        'woreda': 'Adama',
        'quantityKg': 5,
        'pricePerKg': 40,
        'status': 'available',
        'createdAt': '2026-11-01T08:00:00.000Z',
        'updatedAt': '2026-11-01T08:00:00.000Z',
        'version': 3,
      };

  /// `GET /crops` answers [list]; `GET /crops/{id}` answers from [byId],
  /// and 404 for any other id.
  void answer({
    List<Map<String, dynamic>> list = const [],
    Map<String, Object> byId = const {},
  }) {
    when(
      () => api.get<Map<String, dynamic>>(
        any(),
        queryParameters: any(named: 'queryParameters'),
      ),
    ).thenAnswer((inv) async {
      final path = inv.positionalArguments.first as String;
      if (path == '/crops') return {'crops': list};
      final reply = byId[path.substring('/crops/'.length)];
      if (reply is Exception) throw reply;
      if (reply is Map<String, dynamic>) return {'crop': reply};
      throw const NotFoundException('Crop listing not found.');
    });
  }

  /// A `crop_listing` [action] of [listingId] refused for good.
  Future<SyncOperation> rejected(String listingId, String action) async {
    final op = await queue.enqueue(
      userId: 'me',
      entityType: 'crop_listing',
      entityId: listingId,
      action: action,
      data: '{"listingId":"$listingId","version":3}',
      operationId: 'op-$listingId-$action',
    );
    await queue.markAsRejected(op.operationId);
    return op;
  }

  group('CropPhotoCleanup', () {
    test('a listing whose row is gone loses its files and its folder',
        () async {
      final paths = await putWithPhotos(_a);
      await isar.writeTxn(() => isar.cropListings.deleteByListingId(_a));

      await cleanup.afterRemoval([_a]);

      for (final path in paths) {
        expect(File(path).existsSync(), isFalse);
      }
      expect(folderOf(_a).existsSync(), isFalse);
    });

    test('a row that is there again keeps the files it points at', () async {
      final paths = await putWithPhotos(_a);

      await cleanup.afterRemoval([_a]);

      for (final path in paths) {
        expect(File(path).existsSync(), isTrue);
      }
    });

    test('a row back without its files loses them', () async {
      final paths = await putWithPhotos(_a);
      await isar.writeTxn(() => isar.cropListings.putByListingId(listing(_a)));

      await cleanup.afterRemoval([_a]);

      for (final path in paths) {
        expect(File(path).existsSync(), isFalse);
      }
      expect(folderOf(_a).existsSync(), isFalse);
    });

    test('a file another row points at stays; the rest go', () async {
      final paths = await putWithPhotos(_a);
      await isar.writeTxn(() async {
        await isar.cropListings.deleteByListingId(_a);
        await isar.cropListings.put(
          listing(_b)
            ..photos = [
              CropPhoto()
                ..photoId = 'shared'
                ..localPath = paths.first,
            ],
        );
      });

      await cleanup.afterRemoval([_a]);

      expect(File(paths.first).existsSync(), isTrue);
      expect(File(paths.last).existsSync(), isFalse);
      expect(folderOf(_a).existsSync(), isTrue);
    });

    test('ids without files, or a store that fails, change nothing', () async {
      final paths = await putWithPhotos(_b);

      await cleanup.afterRemoval(['crop-1', _a]);
      await CropPhotoCleanup(
        isar: isar,
        files: CropPhotoFileStore(
          documentsDirectory: () async => throw StateError('no documents'),
        ),
      ).afterRemoval([_a]);

      for (final path in paths) {
        expect(File(path).existsSync(), isTrue);
      }
    });
  });

  group('the revert of a refused listing change', () {
    test('a refused create takes the photos it kept', () async {
      final repository = CropListingRepository(
        isar: isar,
        syncQueue: queue,
        photoFiles: files,
      );
      await repository.createListing(
        farmerId: 'me',
        cropType: 'teff',
        quantity: 5,
        pricePerKg: 40,
        latitude: 9,
        longitude: 38,
        locationName: 'Adama',
        description: '',
        photos: testCropPhotos(),
        listingId: _a,
      );
      expect(folderOf(_a).listSync(), hasLength(2));
      final op = (await isar.syncOperations.where().findAll()).single;
      await queue.markAsRejected(op.operationId);

      await buildSync(userId: 'me')
          .revertRejected(op, 'REPUTATION_RESTRICTED: restricted');

      expect(await load(_a), isNull);
      expect(folderOf(_a).existsSync(), isFalse);
    });

    test('a 404 or a 403 on the read removes the listing and its photos',
        () async {
      final cases = <String, Exception>{
        _a: const NotFoundException('Crop listing has been deleted.'),
        _b: const AuthException('Forbidden', 403, 'CROP_FORBIDDEN'),
      };
      answer(byId: cases);
      for (final MapEntry(key: listingId, value: error) in cases.entries) {
        await putWithPhotos(listingId);
        final op = await rejected(listingId, 'delete');

        await buildSync(userId: 'me')
            .revertRejected(op, 'CROP_HAS_ACTIVE_ORDERS: x');

        expect(await load(listingId), isNull, reason: '$error');
        expect(folderOf(listingId).existsSync(), isFalse, reason: '$error');
      }
    });

    test('a failed read keeps the listing and its photos', () async {
      answer(byId: {_a: const NetworkException()});
      final paths = await putWithPhotos(_a);
      final op = await rejected(_a, 'delete');

      await buildSync(userId: 'me')
          .revertRejected(op, 'CROP_HAS_ACTIVE_ORDERS: x');

      expect(await load(_a), isNotNull);
      for (final path in paths) {
        expect(File(path).existsSync(), isTrue);
      }
    });
  });

  group('a conflict answered with a deleted row', () {
    SyncOperation op(String listingId) => SyncOperation()
      ..operationId = 'op-$listingId'
      ..idempotencyKey = 'me:crop_listing:$listingId:update:1'
      ..entityType = 'crop_listing'
      ..entityId = listingId
      ..action = 'update'
      ..data = '{}'
      ..status = SyncStatus.syncing
      ..retryCount = 0
      ..createdAt = DateTime.now().toUtc();

    test('removes the listing and its photos; a live row keeps them', () async {
      final resolver = ConflictResolver(isar, photoCleanup: cleanup);
      await putWithPhotos(_a);
      final kept = await putWithPhotos(_b);

      await resolver.resolve(
        operation: op(_a),
        serverData: {
          ...serverCrop(_a),
          'quantity': 5,
          'status': 'deleted',
          'deletedAt': '2026-11-12T08:00:00Z',
        },
        serverVersion: 4,
      );
      await resolver.resolve(
        operation: op(_b),
        serverData: {...serverCrop(_b), 'quantity': 4},
        serverVersion: 4,
      );

      expect(await load(_a), isNull);
      expect(folderOf(_a).existsSync(), isFalse);
      expect((await load(_b))!.quantity, 4);
      for (final path in kept) {
        expect(File(path).existsSync(), isTrue);
      }
    });
  });

  group('the crop pulls', () {
    test("pullCrops: a deleted row takes the farmer's photos", () async {
      await putWithPhotos(_a);
      final kept = await putWithPhotos(_b);
      answer(
        list: [
          {...serverCrop(_a), 'status': 'deleted'},
          serverCrop(_b),
        ],
      );

      await buildSync(userId: 'me').pullCrops();

      expect(await load(_a), isNull);
      expect(folderOf(_a).existsSync(), isFalse);
      // The listing still on the market keeps the files it took.
      expect(
        (await load(_b))!.photos.map((p) => p.localPath),
        containsAll(kept),
      );
      for (final path in kept) {
        expect(File(path).existsSync(), isTrue);
      }
    });

    test(
        "pullCrops: another user's listing made on this phone goes with its "
        'photos, unless a change of it waits to upload', () async {
      for (final waiting in [false, true]) {
        await isar.writeTxn(() => isar.clear());
        await putWithPhotos(_a, farmerId: 'previous');
        final protected = await putWithPhotos(_c, farmerId: 'previous');
        if (waiting) {
          await queue.enqueue(
            userId: 'previous',
            entityType: 'crop_listing',
            entityId: _c,
            action: 'create',
            data: '{"listingId":"$_c"}',
            operationId: 'op-$_c',
          );
        }
        answer();

        await buildSync(userId: 'me').pullCrops();

        expect(await load(_a), isNull, reason: 'waiting: $waiting');
        expect(folderOf(_a).existsSync(), isFalse, reason: 'waiting: $waiting');
        expect(await load(_c) != null, waiting);
        for (final path in protected) {
          expect(File(path).existsSync(), waiting, reason: 'waiting: $waiting');
        }
      }
    });

    // Review of FUP-488: the stale delete drops the row and the server's
    // copy comes back without the phone's paths, so nothing points at the
    // files any more.
    test(
        "pullCrops: another user's listing the server still lists keeps its "
        'row and loses the files', () async {
      final paths = await putWithPhotos(_a, farmerId: 'previous');
      answer(list: [serverCrop(_a, farmerId: 'previous')]);

      await buildSync(userId: 'me').pullCrops();

      final row = (await load(_a))!;
      expect(row.photos.every((p) => p.localPath == null), isTrue);
      for (final path in paths) {
        expect(File(path).existsSync(), isFalse);
      }
      expect(folderOf(_a).existsSync(), isFalse);
    });

    test(
        'pullOwnCrops: a listing gone by id takes its photos; one with a '
        'change waiting keeps both', () async {
      await putWithPhotos(_a);
      final waiting = await putWithPhotos(_b);
      await queue.enqueue(
        userId: 'me',
        entityType: 'crop_listing',
        entityId: _b,
        action: 'update',
        data: '{"listingId":"$_b","version":3}',
        operationId: 'op-$_b',
      );
      answer();

      expect(await buildSync().pullOwnCrops(farmerId: 'me'), isTrue);

      expect(await load(_a), isNull);
      expect(folderOf(_a).existsSync(), isFalse);
      expect(await load(_b), isNotNull);
      for (final path in waiting) {
        expect(File(path).existsSync(), isTrue);
      }
    });
  });
}
