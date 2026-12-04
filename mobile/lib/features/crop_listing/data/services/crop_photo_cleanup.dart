import 'package:flutter/foundation.dart';
import 'package:isar/isar.dart';

import 'package:wereda_connect/core/models/crop_listing.dart';
import 'package:wereda_connect/features/crop_listing/data/services/crop_photo_file_store.dart';

/// FUP-488: deletes the photo files of crop listings whose rows left the
/// phone (a refused create, a listing the server deleted or no longer lets
/// this farmer read, a marketplace row dropped by the crop pull), so a
/// removed listing does not keep its photos in the app's storage. Mobile
/// only (Isar and files); web keeps no photo files.
class CropPhotoCleanup {
  final Isar _isar;
  final CropPhotoFileStore _files;

  CropPhotoCleanup({required Isar isar, CropPhotoFileStore? files})
      : _isar = isar,
        _files = files ?? CropPhotoFileStore();

  /// Deletes the photo files kept for [listingIds]. Called after the write
  /// that removed their rows. A listing whose row is there again (a pull or
  /// a create in between) keeps its files, and so does any file another row
  /// still points at. Never throws: a file left behind only costs storage.
  Future<void> afterRemoval(Iterable<String> listingIds) async {
    final ids = listingIds.toSet().toList();
    if (ids.isEmpty) return;
    try {
      final rows = await _isar.cropListings.getAllByListingId(ids);
      final gone = await _files.listingsWithPhotos([
        for (var i = 0; i < ids.length; i++)
          if (rows[i] == null) ids[i],
      ]);
      if (gone.isEmpty) return;
      final inUse = await _pathsInUse();
      for (final listingId in gone) {
        await _files.deleteListing(listingId, keep: inUse);
      }
    } on Object catch (e) {
      debugPrint('[CropPhotoCleanup] photo files not deleted: $e');
    }
  }

  /// The photo files the phone's crop listing rows point at.
  Future<Set<String>> _pathsInUse() async {
    final rows = await _isar.cropListings
        .filter()
        .photosElement((photo) => photo.localPathIsNotNull())
        .findAll();
    return {
      for (final row in rows)
        for (final photo in row.photos)
          if (photo.localPath case final path?) path,
    };
  }
}
